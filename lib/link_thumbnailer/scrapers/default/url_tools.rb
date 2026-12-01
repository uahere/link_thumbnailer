# frozen_string_literal: true

require 'addressable/uri'
require 'active_support/core_ext/object/blank'

module LinkThumbnailer
  module Scrapers
    module Default
      # Builds a human-readable short form of a URL, used as a title fallback
      # when a page has none. Kept in sync with vmist-server's UrlTools.short_url.
      module UrlTools
        module_function

        MAX_PATH_LENGTH = 40
        MAX_QUERY_LENGTH = 20
        ELLIPSIS = '...'
        PATH_SEPARATOR = '/'

        # short_url("https://t.me/dou_community/1234567890")
        # => "https://t.me/dou_community/1234567890"
        # short_url("https://example.com/a/b/c/d?x=1&y=2")
        # => "https://example.com/a/.../d?x=1"
        def short_url(url)
          uri = ::Addressable::URI.parse(url.to_s).normalize
          path_parts = uri.path.split(PATH_SEPARATOR).reject(&:empty?)
          return uri.to_s.chomp(PATH_SEPARATOR) if path_parts.empty? && uri.query.nil?

          first_part = truncate_string(path_parts.first || '')
          last_part = truncate_string(path_parts.last || '')
          query_part = process_query(uri.query)

          short_path = build_short_path(first_part, last_part, path_parts.size)
          short_path += "?#{query_part}" if query_part.present?

          "#{uri.scheme}://#{host_with_port(uri)}/#{short_path}"
        end

        # Normalized URIs drop default ports, so any port left is a real one.
        def host_with_port(uri)
          uri.port ? "#{uri.host}:#{uri.port}" : uri.host
        end

        def truncate_string(str, max_length = MAX_PATH_LENGTH)
          return str if str.length <= max_length

          "#{str[0, max_length - ELLIPSIS.length]}#{ELLIPSIS}"
        end

        def process_query(query)
          return if query.blank?

          # Split raw query to preserve original encoding (e.g. + signs)
          query_parts = query.split('&').reject { |part| part.empty? || part.split('=', 2).first.start_with?('_') }
          first_part = query_parts.first
          return unless first_part

          truncate_string(first_part, MAX_QUERY_LENGTH)
        end

        def build_short_path(first_part, last_part, parts_size)
          case parts_size
          when 0 then ''
          when 1 then first_part
          when 2 then "#{first_part}/#{last_part}"
          else "#{first_part}/#{ELLIPSIS}/#{last_part}"
          end
        end
      end
    end
  end
end
