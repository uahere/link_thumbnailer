# frozen_string_literal: true

require 'delegate'
require 'uri'
require 'net/http/persistent'
require 'addressable/uri'
require 'link_thumbnailer/models/http_response'

module LinkThumbnailer
  class Processor < ::SimpleDelegator

    # Raised from inside the Net::HTTP block to abort a response whose body
    # we don't need (PDF, archive, image...). Net::HTTP::Persistent closes the
    # connection on any exception, so the file is never downloaded.
    class SkipBody < StandardError
      attr_reader :response

      def initialize(response)
        @response = response
        super('response body skipped')
      end
    end
    private_constant :SkipBody

    HTTP_ERRORS = [
      ::Net::HTTPExceptions,
      ::SocketError,
      ::Timeout::Error,
      ::Net::HTTP::Persistent::Error
    ].freeze

    attr_accessor :url
    attr_reader   :config, :http, :redirect_count

    def initialize
      @config = ::LinkThumbnailer.page.config
      @http   = ::Net::HTTP::Persistent.new

      super(config)
    end

    def start(url)
      call(url)
    ensure
      shutdown
    end

    def call(url = '', redirect_count = 0, headers = {})
      self.url        = url
      @redirect_count = redirect_count

      raise ::LinkThumbnailer::RedirectLimit if too_many_redirections?

      with_valid_url do
        set_http_headers(headers)
        set_http_options
        perform_request
      end
    rescue *HTTP_ERRORS => e
      raise ::LinkThumbnailer::HTTPError.new(e.message)
    end

    private

    def shutdown
      http.shutdown
    end

    def with_valid_url
      raise ::LinkThumbnailer::BadUriFormat unless valid_url_format?
      yield if block_given?
    end

    def set_http_headers(headers = {})
      headers.each { |k, v| http.headers[k] = v }
      http.override_headers['User-Agent'] = user_agent
      http.override_headers['Accept-Language'] = accept_language
      config.http_override_headers.each { |k, v| http.override_headers[k] = v }
    end

    def set_http_options
      http.verify_mode  = ::OpenSSL::SSL::VERIFY_NONE unless ssl_required?
      http.open_timeout = http_open_timeout
      http.read_timeout = http_read_timeout
      apply_proxy
    end

    # Re-enables the proxy on every hop (the fallback in request_in_chunks
    # may have dropped it). Assigning a proxy drops pooled connections, so
    # only do it when the setting actually changes.
    def apply_proxy
      desired = proxy_uri
      return if defined?(@applied_proxy) && @applied_proxy == desired

      http.proxy     = desired
      @applied_proxy = desired
    end

    def perform_request
      response          = request_in_chunks
      headers           = {}
      headers['Cookie'] = response['Set-Cookie'] if response['Set-Cookie'].present?

      case response
      when ::Net::HTTPSuccess
        body = @body_skipped ? String.new : response.body
        ::LinkThumbnailer::Models::HttpResponse.new(Response.new(response, body))
      when ::Net::HTTPRedirection
        call(
          resolve_relative_url(response['location'].to_s),
          redirect_count + 1,
          headers
        )
      else
        response.error!
      end
    end

    # The body is only downloaded for documents we are going to parse; for
    # anything else (direct file links) it is skipped, see SkipBody.
    def request_in_chunks
      @body_skipped = false
      body          = String.new
      response = http.request(url) do |resp|
        check_response_format!(resp)
        raise SkipBody.new(resp) if skip_body?(resp)
        raise ::LinkThumbnailer::DownloadSizeLimit if too_big_download_size?(resp.content_length)

        resp.read_body do |chunk|
          body.concat(chunk)
          raise ::LinkThumbnailer::DownloadSizeLimit if too_big_download_size?(body.bytesize)
        end
      end

      response.body = body
      response
    rescue SkipBody => e
      @body_skipped = true
      e.response
    rescue *HTTP_ERRORS => e
      raise e unless http.proxy_uri

      # The proxy failed: retry the same hop with a direct connection.
      http.proxy     = nil
      @applied_proxy = nil
      request_in_chunks
    end

    def skip_body?(response)
      response.is_a?(::Net::HTTPSuccess) &&
        !::LinkThumbnailer::Models::HttpResponse.parseable?(response['Content-Type'], response['Content-Disposition'])
    end

    def check_response_format!(response)
      return unless config.raise_on_invalid_format
      return unless response.is_a?(::Net::HTTPSuccess)
      return if valid_response_format?(response)

      raise ::LinkThumbnailer::FormatNotSupported.new(response['Content-Type'])
    end

    # Handles absolute, root-relative, path-relative and protocol-relative
    # (//host/path) locations, keeping the port of the current URL.
    def resolve_relative_url(location)
      ::URI.join(url.to_s, ::Addressable::URI.parse(location).normalize.to_s).to_s
    rescue ::URI::Error, ::Addressable::URI::InvalidURIError
      raise ::LinkThumbnailer::BadUriFormat, location
    end

    def proxy_uri
      return if proxy.blank?
      return :ENV if proxy == :ENV

      ::URI.parse(proxy.to_s)
    end

    def redirect_limit
      config.redirect_limit
    end

    def user_agent
      config.user_agent
    end

    def accept_language
      config.accept_language
    end

    def proxy
      config.proxy
    end

    def http_open_timeout
      config.http_open_timeout
    end

    def http_read_timeout
      config.http_read_timeout
    end

    def ssl_required?
      config.verify_ssl
    end

    def download_size_limit
      config.download_size_limit
    end

    def too_many_redirections?
      redirect_count > redirect_limit
    end

    def valid_url_format?
      url.is_a?(::URI::HTTP)
    end

    def valid_response_format?(response)
      return true unless config.raise_on_invalid_format
      return true if response['Content-Type'] =~ /text\/html/
      return true if response['Content-Type'] =~ /application\/html/
      return true if response['Content-Type'] =~ /application\/xhtml\+xml/
      return true if response['Content-Type'] =~ /application\/xml/
      return true if response['Content-Type'] =~ /text\/xml/
      return true if response['Content-Type'] =~ /text\/plain/
      false
    end

    def too_big_download_size?(size)
      size.to_i > download_size_limit.to_i
    end

    def url=(url)
      normalized_url = ::Addressable::URI.parse(url.to_s).normalize.to_s
      @url = ::URI.parse(normalized_url)
    end

  end
end
