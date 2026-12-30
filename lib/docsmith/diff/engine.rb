# frozen_string_literal: true

module Docsmith
  module Diff
    module Engine
      # Anything else is diffed by line.
      PARSERS = {
        "markdown" => Parsers::Markdown,
        "html"     => Parsers::Html
      }.freeze

      # @param version_a [Docsmith::DocumentVersion] the older version
      # @param version_b [Docsmith::DocumentVersion] the newer version
      # @return [Docsmith::Diff::Result]
      def self.between(version_a, version_b)
        content_type = version_a.content_type.to_s
        old_content  = version_a.content.to_s
        new_content  = version_b.content.to_s

        Result.new(
          content_type: content_type,
          from_version: version_a.version_number,
          to_version:   version_b.version_number,
          changes:      PARSERS.fetch(content_type, Renderers::Base).new.compute(old_content, new_content),
          old_content:  old_content,
          new_content:  new_content
        )
      end
    end

    def self.between(version_a, version_b)
      Engine.between(version_a, version_b)
    end
  end
end
