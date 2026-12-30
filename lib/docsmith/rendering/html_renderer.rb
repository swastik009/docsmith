# frozen_string_literal: true

require "cgi"
require "json"

module Docsmith
  module Rendering
    # Markdown and JSON are shown as escaped source. HTML goes through
    # Configuration#html_sanitizer.
    class HtmlRenderer
      # @param version [Docsmith::DocumentVersion]
      # @return [String]
      def render(version, **_options)
        content = version.content.to_s

        case version.content_type.to_s
        when "html"     then sanitize_html(content)
        when "markdown" then pre(content, "docsmith-markdown")
        when "json"     then pre(JSON.pretty_generate(JSON.parse(content)), "docsmith-json")
        else pre(content)
        end
      rescue JSON::ParserError
        pre(content)
      end

      private

      def pre(text, css_class = nil)
        %(<pre#{%( class="#{css_class}") if css_class}>#{CGI.escapeHTML(text)}</pre>)
      end

      def sanitize_html(content)
        sanitizer = Docsmith.configuration.html_sanitizer
        return pre(content, "docsmith-html") if sanitizer.nil?
        return content if sanitizer == :unsafe_raw
        return sanitizer.call(content).to_s if sanitizer.respond_to?(:call)

        raise Docsmith::InvalidHtmlSanitizer,
          "html_sanitizer must respond to #call, or be :unsafe_raw or nil. Got: #{sanitizer.inspect}"
      end
    end
  end
end
