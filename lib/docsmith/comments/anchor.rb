# frozen_string_literal: true

require "digest"

module Docsmith
  module Comments
    # Text ranges for inline comments, relocatable when the content changes.
    module Anchor
      ACTIVE   = "active"
      DRIFTED  = "drifted"
      ORPHANED = "orphaned"

      # @param end_offset [Integer] exclusive
      # @return [Hash] anchor_data
      def self.build(content, start_offset:, end_offset:)
        anchored_text = content[start_offset...end_offset].to_s
        {
          start_offset:  start_offset,
          end_offset:    end_offset,
          content_hash:  Digest::SHA256.hexdigest(anchored_text),
          anchored_text: anchored_text,
          status:        ACTIVE
        }
      end

      # Relocates an anchor in new content. ACTIVE if it did not move, DRIFTED if
      # the text was found elsewhere, ORPHANED if it is gone.
      #
      # @param content [String] new version content
      # @param anchor_data [Hash] existing anchor_data (string keys from JSON storage)
      # @param edits [Array<Hash>] Diff::Result#changes from the anchor's version to the
      #   new one; tells repeated occurrences of the same text apart
      # @return [Hash] updated anchor_data
      def self.migrate(content, anchor_data, edits: [])
        text = anchor_data["anchored_text"].to_s
        return anchor_data.merge("status" => ORPHANED) if text.empty?

        start    = anchor_data["start_offset"]
        expected = shift(start.to_i, edits)
        # ponytail: if the anchored occurrence was deleted, the nearest other one
        # wins. DRIFTED is the caller's cue to re-check.
        index = [content.rindex(text, expected), content.index(text, expected)]
                .compact.min_by { |i| (i - expected).abs }
        return anchor_data.merge("status" => ORPHANED) unless index

        anchor_data.merge(
          "start_offset" => index,
          "end_offset"   => index + text.length,
          "status"       => index == start ? ACTIVE : DRIFTED
        )
      end

      # Where an old offset lands in the new content.
      def self.shift(offset, edits)
        edit = edits.reverse_each.find { |e| e[:old][:end] <= offset }
        edit ? offset + edit[:new][:end] - edit[:old][:end] : offset
      end
      private_class_method :shift
    end
  end
end
