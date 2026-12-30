# frozen_string_literal: true

module Docsmith
  # A versioned document: standalone, or the shadow of a Versionable record (subject).
  class Document < ActiveRecord::Base
    self.table_name = "docsmith_documents"

    belongs_to :subject, polymorphic: true, optional: true
    has_many :document_versions,
             -> { order(:version_number) },
             foreign_key: :document_id,
             class_name:  "Docsmith::DocumentVersion",
             dependent:   :destroy
    has_many :version_tags,
             through:    :document_versions,
             class_name: "Docsmith::VersionTag"

    validates :content_type, presence: true,
              inclusion: { in: %w[html markdown json] }

    # @return [Docsmith::DocumentVersion, nil] latest version by version_number
    def current_version
      document_versions.last
    end

    # Finds or creates the record's document. Creation locks the record's row so
    # concurrent first saves cannot create two.
    # @param field [Symbol, nil] ignored; content_field comes from class config
    # @return [Docsmith::Document]
    def self.from_record(record, field: nil)
      find_by(subject: record) || transaction do
        klass = record.class
        klass.unscoped.lock.where(klass.primary_key => record.id).pick(klass.primary_key)
        find_or_create_by!(subject: record) do |doc|
          config = klass.try(:docsmith_resolved_config) || Configuration.resolve({}, Docsmith.configuration)
          doc.content_type = config[:content_type].to_s
          doc.title        = record.respond_to?(:title) ? record.title.to_s : klass.name
        end
      end
    end
  end
end
