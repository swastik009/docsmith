# frozen_string_literal: true

module Docsmith
  module Events
    # Immutable payload for all Docsmith events.
    # Fields on every event: record, document, version, author.
    # Extra fields by event:
    #   version_restored → from_version
    #   version_tagged   → tag_name
    #   comment_added/orphaned → comment
    Event = Struct.new(
      :record, :document, :version, :author,
      :from_version, :tag_name,
      :comment,
      keyword_init: true
    )
  end
end
