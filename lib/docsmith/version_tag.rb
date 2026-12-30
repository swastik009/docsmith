# frozen_string_literal: true

module Docsmith
  # Names are unique per document; document_id is duplicated here so the DB can enforce it.
  class VersionTag < ActiveRecord::Base
    self.table_name = "docsmith_version_tags"

    belongs_to :document,
               class_name:  "Docsmith::Document",
               foreign_key: :document_id
    belongs_to :version,
               class_name:  "Docsmith::DocumentVersion",
               foreign_key: :version_id
    belongs_to :author, polymorphic: true, optional: true

    validates :name,        presence: true
    validates :document_id, presence: true
    validates :version_id,  presence: true
    validates :name, uniqueness: { scope: :document_id,
                                   message: "already exists on this document" }
  end
end
