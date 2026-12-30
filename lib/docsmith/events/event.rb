# frozen_string_literal: true

module Docsmith
  module Events
    # from_version is set on version_restored, tag_name on version_tagged,
    # comment on the comment_* events.
    Event = Struct.new(:record, :document, :version, :author, :from_version, :tag_name, :comment, keyword_init: true)
  end
end
