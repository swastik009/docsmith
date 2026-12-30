# frozen_string_literal: true

module Docsmith
  module Comments
    class Manager
      class << self
        # @param anchor [Hash, nil] { start_offset:, end_offset: } for an inline comment
        # @return [Comments::Comment]
        # @raise [ActiveRecord::RecordNotFound] if version_number does not exist
        def add!(document, version_number:, body:, author:, anchor: nil, parent: nil)
          version = Docsmith::DocumentVersion.find_by!(document: document, version_number: version_number)

          anchor_type = anchor ? "range" : "document"
          anchor_data = if anchor
                          Anchor.build(version.content.to_s,
                                       start_offset: anchor[:start_offset],
                                       end_offset:   anchor[:end_offset])
                        else
                          {}
                        end

          comment = Comment.create!(
            version:     version,
            author:      author,
            body:        body,
            anchor_type: anchor_type,
            anchor_data: anchor_data,
            parent:      parent,
            resolved:    false
          )

          Events::Notifier.instrument(:comment_added,
            record:   document.subject || document,
            document: document,
            version:  version,
            author:   author,
            comment:  comment
          )

          comment
        end

        # @return [Comments::Comment]
        def resolve!(comment, by:)
          comment.update!(resolved: true, resolved_by: by, resolved_at: Time.current)

          document = comment.version.document
          Events::Notifier.instrument(:comment_resolved,
            record:   document.subject || document,
            document: document,
            version:  comment.version,
            author:   by,
            comment:  comment
          )

          comment
        end
      end
    end
  end
end
