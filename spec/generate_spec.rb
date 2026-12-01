# frozen_string_literal: true

require 'spec_helper'

# End-to-end: HTTP response -> processor -> scrapers -> website.
describe 'LinkThumbnailer.generate' do

  let(:url)     { 'http://example.com/some/page' }
  let(:website) { LinkThumbnailer.generate(url) }

  def stub_page(body: '', status: 200, headers: {}, at: url)
    stub_request(:get, at).to_return(status: status, body: body, headers: headers)
  end

  context 'with an HTML page' do
    before do
      stub_page(
        body: '<html><head><title> Hello </title><meta property="og:image" content="http://example.com/og.png"></head><body></body></html>',
        headers: { 'Content-Type' => 'text/html; charset=utf-8' }
      )
    end

    it { expect(website.title).to eq('Hello') }
    it { expect(website.images.map { |i| i.src.to_s }).to eq(['http://example.com/og.png']) }
    it { expect(website.http_response.code).to eq('200') }
    it { expect(website.http_response).to be_html }
    it { expect(website.as_json[:http_response][:code]).to eq('200') }
  end

  context 'with an HTML page without a title' do
    before { stub_page(body: '<html><body>x</body></html>', headers: { 'Content-Type' => 'text/html' }) }

    it 'falls back to the short url' do
      expect(website.title).to eq('http://example.com/some/page')
    end
  end

  context 'without a Content-Type header' do
    before { stub_page(body: '<html><head><title>No type</title></head></html>') }

    it 'still parses the body as HTML' do
      expect(website.title).to eq('No type')
    end
  end

  context 'with an image URL without an extension' do
    before { stub_page(body: "\x89PNG\r\n\x1a\n\x00\xFF".b * 10, headers: { 'Content-Type' => 'image/png' }) }

    it { expect(website.images.map { |i| i.src.to_s }).to eq([url]) }
    it { expect(website.title).to eq(url) }
    it { expect(website.description).to be_nil }
  end

  context 'with a GIF' do
    before { stub_page(body: 'GIF89a'.b, headers: { 'Content-Type' => 'image/gif' }) }

    it { expect(website.images).to be_empty }
  end

  context 'with a direct .jpg link' do
    let(:url) { 'http://example.com/photo.jpg' }

    before { stub_page(body: '<html></html>', headers: { 'Content-Type' => 'text/html' }) }

    it { expect(website.images.map { |i| i.src.to_s }).to eq([url]) }
  end

  context 'with a PDF' do
    let(:url) { 'http://example.com/docs/file.pdf' }

    before { stub_page(body: '%PDF-1.4 binary', headers: { 'Content-Type' => 'application/pdf' }) }

    it { expect(website.title).to eq('http://example.com/docs/file.pdf') }
    it { expect(website.images).to be_empty }
    it { expect(website.http_response.body).to eq('') }
  end

  context 'with an attachment served as text/html' do
    before do
      stub_page(
        body: '<html><head><title>Should not be parsed</title></head></html>',
        headers: { 'Content-Type' => 'text/html', 'Content-Disposition' => 'attachment; filename="x.html"' }
      )
    end

    it { expect(website.title).to eq('http://example.com/some/page') }
  end

  context 'with a relative redirect' do
    before do
      stub_page(status: 301, headers: { 'Location' => 'other' })
      stub_page(at: 'http://example.com/some/other', body: '<title>Moved</title>', headers: { 'Content-Type' => 'text/html' })
    end

    it { expect(website.title).to eq('Moved') }
    it { expect(website.url.to_s).to eq('http://example.com/some/other') }
  end

  context 'with raise_on_invalid_format' do
    let(:website) { LinkThumbnailer.generate(url, raise_on_invalid_format: true) }

    before { stub_page(body: '%PDF', headers: { 'Content-Type' => 'application/pdf' }) }

    it { expect { website }.to raise_error(LinkThumbnailer::FormatNotSupported) }
  end

  context 'with a body over the download limit' do
    let(:website) { LinkThumbnailer.generate(url, download_size_limit: 10) }

    before { stub_page(body: '<html>' + 'x' * 100, headers: { 'Content-Type' => 'text/html' }) }

    it { expect { website }.to raise_error(LinkThumbnailer::DownloadSizeLimit) }
  end

  context 'with a 404' do
    before { stub_page(status: 404) }

    it { expect { website }.to raise_error(LinkThumbnailer::HTTPError) }
  end

end

describe 'LinkThumbnailer.generate through a proxy' do

  let(:url) { 'http://example.com/' }

  context 'when the proxy fails' do
    before do
      stub_request(:get, url)
        .to_raise(SocketError.new('proxy down')).then
        .to_return(status: 200, body: '<title>Direct</title>', headers: { 'Content-Type' => 'text/html' })
    end

    it 'retries the request without the proxy' do
      expect(LinkThumbnailer.generate(url, proxy: 'http://127.0.0.1:1').title).to eq('Direct')
    end
  end

  context 'when the direct request fails too' do
    before { stub_request(:get, url).to_raise(SocketError.new('down')) }

    it { expect { LinkThumbnailer.generate(url, proxy: 'http://127.0.0.1:1') }.to raise_error(LinkThumbnailer::HTTPError) }
  end

  context 'without a proxy' do
    before { stub_request(:get, url).to_raise(SocketError.new('down')).then.to_return(status: 200) }

    it 'does not retry' do
      expect { LinkThumbnailer.generate(url) }.to raise_error(LinkThumbnailer::HTTPError)
    end
  end

end

describe 'LinkThumbnailer.generate with relative og:image' do

  {
    '/img/a.png'          => 'http://foo.com/img/a.png',
    'img/a.png'           => 'http://foo.com/news/img/a.png',
    '//cdn.foo.com/a.png' => 'http://cdn.foo.com/a.png',
    'https://x.com/a.png' => 'https://x.com/a.png'
  }.each do |content, expected|
    it "resolves #{content}" do
      stub_request(:get, 'http://foo.com/news/item').to_return(
        status: 200,
        body: %(<html><head><meta property="og:image" content="#{content}"></head><body><img src="/logo.svg"></body></html>),
        headers: { 'Content-Type' => 'text/html' }
      )
      expect(LinkThumbnailer.generate('http://foo.com/news/item').images.map { |i| i.src.to_s }).to eq([expected])
    end
  end

end
