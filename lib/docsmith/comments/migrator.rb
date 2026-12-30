# frozen_string_literal: true

module Docsmith
  module Comments
    # Copies comment threads from one version to another, re-anchoring range
    # comments. Safe to re-run: a copy remembers its original in
    # anchor_data["source_comment_id"], so existing copies are skipped.
    class Migrator
      class << self
        # @param document [Docsmith::Document]
        # @param from [Integer] source version_number
        # @param to [Integer] target version_number
        # @return [void]
        def migrate!(document, from:, to:)
          from_version = Docsmith::DocumentVersion.find_by!(document: document, version_number: from)
          to_version   = Docsmith::DocumentVersion.find_by!(document: document, version_number: to)
          edits        = Docsmith::Diff.between(from_version, to_version).changes
          existing     = to_version.comments.to_a.index_by { |c| source_id(c) }
          by_parent    = from_version.comments.order(:id).group_by(&:parent_id)

          Comment.transaction { copy(by_parent, nil, nil, to_version, edits, existing) }
        end

        private

        def copy(by_parent, old_parent_id, new_parent, to_version, edits, existing)
          by_parent.fetch(old_parent_id, []).each do |comment|
            copied = existing[source_id(comment)] || copy_one(comment, new_parent, to_version, edits)
            copy(by_parent, comment.id, copied, to_version, edits, existing)
          end
        end

        def copy_one(comment, parent, to_version, edits)
          anchor = anchor_hash(comment)
          anchor = Anchor.migrate(to_version.content.to_s, anchor, edits: edits) if comment.anchor_type == "range"

          copied = Comment.create!(
            comment.attributes.except("id", "created_at", "updated_at").merge(
              "version_id"  => to_version.id,
              "parent_id"   => parent&.id,
              "anchor_data" => anchor.merge("source_comment_id" => source_id(comment))
            )
          )
          notify_orphaned(copied) if anchor["status"] == Anchor::ORPHANED
          copied
        end

        def source_id(comment)
          anchor_hash(comment)["source_comment_id"] || comment.id
        end

        # Rows written with a pre-serialized String read back as a String.
        def anchor_hash(comment)
          comment.anchor_data.is_a?(Hash) ? comment.anchor_data : {}
        end

        def notify_orphaned(comment)
          document = comment.version.document
          Events::Notifier.instrument(:comment_orphaned, record: document.subject || document,
            document: document, version: comment.version, author: nil, comment: comment)
        end
      end
    end
  end
end
