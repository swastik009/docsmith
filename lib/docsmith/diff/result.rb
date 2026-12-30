# frozen_string_literal: true

module Docsmith
  module Diff
    class Result
      attr_reader :content_type, :from_version, :to_version

      # Grouped edits: { type: :insert|:delete|:replace, old: span, new: span },
      # where a span is { start:, end:, line:, column:, text: }.
      # @return [Array<Hash>]
      attr_reader :changes

      # to_html shows the unchanged text only when both contents are given.
      def initialize(content_type:, from_version:, to_version:, changes:, old_content: nil, new_content: nil)
        @content_type = content_type
        @from_version = from_version
        @to_version   = to_version
        @changes      = changes
        @old_content  = old_content
        @new_content  = new_content
      end

      def insertions   = count(:insert)
      def deletions    = count(:delete)
      def replacements = count(:replace)

      # A replacement counts once, not as an insertion plus a deletion.
      # @return [Hash] string-keyed counts
      def stats
        {
          "insertions"   => insertions,
          "deletions"    => deletions,
          "replacements" => replacements,
          "total"        => changes.length
        }
      end

      # The whole document as escaped HTML, with edits in <ins>/<del>.
      # @return [String]
      def to_html
        renderer = Renderers::Registry.for(content_type).new
        # Custom renderers written for 0.2.0 take only the edits.
        return renderer.render_html(changes) if renderer.method(:render_html).arity == 1

        renderer.render_html(changes, @old_content, @new_content)
      end

      # Defined so a Result nested in a larger payload serializes correctly too.
      # @return [Hash] string-keyed, JSON-ready
      def as_json(_options = nil)
        {
          "schema_version" => Docsmith::JSON_SCHEMA_VERSION,
          "content_type"   => content_type,
          "from_version"   => from_version,
          "to_version"     => to_version,
          "stats"          => stats,
          "changes"        => changes.map do |change|
            { "type" => change[:type].to_s, "old" => change[:old].stringify_keys, "new" => change[:new].stringify_keys }
          end
        }
      end

      # Forwards args so JSON.pretty_generate indents a nested Result.
      def to_json(*args)
        as_json.to_json(*args)
      end

      private

      def count(type)
        changes.count { |c| c[:type] == type }
      end
    end
  end
end
