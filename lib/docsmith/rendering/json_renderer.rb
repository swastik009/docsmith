# frozen_string_literal: true

require "json"

module Docsmith
  module Rendering
    # One envelope for every content type. "content" is the exact stored string,
    # so an export always matches what was versioned.
    class JsonRenderer
      # @return [String]
      def render(version, include_parsed: false, **_options)
        to_h(version, include_parsed: include_parsed).to_json
      end

      # The author is type and id only: the gem cannot know which of its fields are private.
      #
      # @param include_parsed [Boolean] add "data" with the parsed document (json only)
      # @return [Hash] string-keyed, JSON-ready
      # @raise [Docsmith::InvalidJsonContent] if include_parsed is set and content does not parse
      def to_h(version, include_parsed: false, **_options)
        envelope = {
          "schema_version" => Docsmith::JSON_SCHEMA_VERSION,
          "document_id"    => version.document_id,
          "version_number" => version.version_number,
          "content_type"   => version.content_type.to_s,
          "content"        => version.content.to_s,
          "change_summary" => version.change_summary,
          "author"         => author_for(version),
          "metadata"       => version.metadata,
          "created_at"     => version.created_at&.utc&.iso8601(3)
        }

        return envelope unless include_parsed && envelope["content_type"] == "json"

        envelope.merge("data" => parse(envelope["content"], version))
      end

      private

      def author_for(version)
        return nil if version.author_type.nil? && version.author_id.nil?

        { "type" => version.author_type, "id" => version.author_id }
      end

      def parse(content, version)
        JSON.parse(content)
      rescue JSON::ParserError => e
        raise Docsmith::InvalidJsonContent,
              "version #{version.version_number} of document #{version.document_id} " \
              "has content_type \"json\" but its content does not parse: #{e.message}"
      end
    end
  end
end
