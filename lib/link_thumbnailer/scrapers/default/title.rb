# frozen_string_literal: true

require 'link_thumbnailer/scrapers/default/base'
require 'link_thumbnailer/scrapers/default/url_tools'

module LinkThumbnailer
  module Scrapers
    module Default
      class Title < ::LinkThumbnailer::Scrapers::Default::Base

        # Not only HTML: direct file/image links still get a short-URL title.
        def applicable?
          true
        end

        def value
          if model&.text.present?
            model.to_s
          else
            ::LinkThumbnailer::Scrapers::Default::UrlTools.short_url(website.url)
          end
        end

        private

        def model
          modelize(node)
        end

        def node
          document.css(attribute_name)
        end

      end
    end
  end
end
