# frozen_string_literal: true

require 'spec_helper'
require 'link_thumbnailer/scrapers/default/url_tools'

describe LinkThumbnailer::Scrapers::Default::UrlTools do
  describe '.short_url' do
    {
      'https://example.com/'                         => 'https://example.com',
      'https://t.me/dou_community'                   => 'https://t.me/dou_community',
      'https://t.me/dou_community/1234567890'        => 'https://t.me/dou_community/1234567890',
      'https://example.com/a/b/c/d'                  => 'https://example.com/a/.../d',
      'https://example.com/a/b/c/d?_ga=1&q=a+b&z=2'  => 'https://example.com/a/.../d?q=a+b',
      'https://example.com/?x=1'                     => 'https://example.com/?x=1',
      'https://example.com:443/a'                    => 'https://example.com/a',
      'http://example.com:8080/a'                    => 'http://example.com:8080/a',
      "https://example.com/#{'a' * 50}"              => "https://example.com/#{'a' * 37}...",
      'https://example.com/p?query=verylongvalue123' => 'https://example.com/p?query=verylongval...'
    }.each do |url, expected|
      it("shortens #{url}") { expect(described_class.short_url(url)).to eq(expected) }
    end
  end
end
