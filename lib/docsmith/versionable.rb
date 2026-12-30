# frozen_string_literal: true

module Docsmith
  # ActiveRecord mixin that adds full versioning to any model.
  #
  # Usage:
  #   class Article < ApplicationRecord
  #     include Docsmith::Versionable
  #     docsmith_config { content_field :body; content_type :markdown }
  #   end
  module Versionable
    def self.included(base)
      base.extend(ClassMethods)
      base.after_save(:_docsmith_auto_save_callback)
      base.after_destroy(:_docsmith_destroy_history)
    end

    # A dup is a new record: it must not write into the original's history.
    def initialize_dup(other)
      super
      @_docsmith_document = nil
    end

    module ClassMethods
      # Unset keys fall through to Docsmith.configure, then gem defaults.
      # @return [Docsmith::ClassConfig]
      def docsmith_config(&block)
        @_docsmith_class_config ||= Docsmith::ClassConfig.new
        @_docsmith_class_config.instance_eval(&block) if block_given?
        @_docsmith_class_config
      end

      def docsmith_resolved_config
        Docsmith::Configuration.resolve(
          @_docsmith_class_config&.settings || {},
          Docsmith.configuration
        )
      end
    end

    # Snapshots the current content. Returns nil if it matches the latest version,
    # unless that is an anonymous auto-save and an author or summary is given.
    #
    # @return [Docsmith::DocumentVersion, nil]
    # @raise [Docsmith::InvalidContentField] if the content is not a String
    def save_version!(author:, summary: nil)
      _sync_docsmith_content!
      Docsmith::VersionManager.save!(
        _docsmith_document,
        author:  author,
        summary: summary,
        config:  self.class.docsmith_resolved_config
      )
    end

    # Debounced auto-save. Returns nil if auto_save is off, the content is
    # unchanged, or the debounce window has not elapsed. In the last case the edit
    # is held on the document and versioned before anything overwrites it.
    #
    # @return [Docsmith::DocumentVersion, nil]
    def auto_save_version!(author: nil)
      config = self.class.docsmith_resolved_config
      return nil unless config[:auto_save]

      debounced = _sync_docsmith_content!(config)
      doc       = _docsmith_document
      return nil if debounced || (doc.content.empty? && doc.last_versioned_at.nil?)

      Docsmith::VersionManager.save!(doc, author: author, config: config)
    end

    # @return [ActiveRecord::Relation<Docsmith::DocumentVersion>] ordered by version_number
    def versions
      _docsmith_document.document_versions
    end

    # @return [Docsmith::DocumentVersion, nil] latest version
    def current_version
      _docsmith_document.current_version
    end

    # @return [Docsmith::DocumentVersion, nil]
    def version(number)
      versions.find_by(version_number: number)
    end

    # Restore to a previous version. Creates a new version with the old content.
    # A debounced edit that has no version yet is versioned first, not lost.
    # Never mutates existing versions.
    #
    # @return [Docsmith::DocumentVersion]
    # @raise [Docsmith::VersionNotFound]
    def restore_version!(number, author:)
      config = self.class.docsmith_resolved_config
      self.class.transaction(requires_new: true) do
        doc = _docsmith_document.reload
        _version_pending_content!(config)
        version = Docsmith::VersionManager.restore!(doc, version: number, author: author, config: config)
        _write_docsmith_content!(config[:content_field], version.content)
        version
      end
    end

    # Names are unique per document.
    # @return [Docsmith::VersionTag]
    def tag_version!(number, name:, author:)
      Docsmith::VersionManager.tag!(
        _docsmith_document, version: number, name: name, author: author)
    end

    # @return [Docsmith::DocumentVersion, nil]
    def tagged_version(tag_name)
      _docsmith_document.version_tags.find_by(name: tag_name)&.version
    end

    # @return [Array<String>] tag names on that version
    def version_tags(number)
      version(number)&.version_tags&.pluck(:name) || []
    end

    # Diff from a version to the latest one.
    # @return [Docsmith::Diff::Result]
    # @raise [ActiveRecord::RecordNotFound] if the version does not exist
    def diff_from(version_number)
      Docsmith::Diff.between(versions.find_by!(version_number: version_number), versions.reorder(version_number: :desc).first!)
    end

    # @return [Docsmith::Diff::Result]
    # @raise [ActiveRecord::RecordNotFound] if either version does not exist
    def diff_between(from_version, to_version)
      Docsmith::Diff.between(versions.find_by!(version_number: from_version), versions.find_by!(version_number: to_version))
    end

    # @param anchor [Hash, nil] { start_offset:, end_offset: } for an inline comment
    # @param parent [Comments::Comment, nil] the comment being replied to
    # @return [Docsmith::Comments::Comment]
    def add_comment!(version:, body:, author:, anchor: nil, parent: nil)
      Comments::Manager.add!(_docsmith_document, version_number: version, body: body,
                                                 author: author, anchor: anchor, parent: parent)
    end

    # @return [ActiveRecord::Relation<Docsmith::Comments::Comment>] on all versions
    def comments
      Comments::Comment.joins(:version).where(docsmith_versions: { document_id: _docsmith_document.id })
    end

    # @param type [Symbol, nil] :document or :range; nil for both
    # @return [ActiveRecord::Relation<Docsmith::Comments::Comment>]
    def comments_on(version:, type: nil)
      found = Comments::Comment.where(version: versions.find_by!(version_number: version))
      type ? found.where(anchor_type: type.to_s) : found
    end

    # @return [ActiveRecord::Relation<Docsmith::Comments::Comment>] on all versions
    def unresolved_comments
      comments.merge(Comments::Comment.unresolved)
    end

    # Copies comment threads to another version. Safe to re-run.
    def migrate_comments!(from:, to:)
      Comments::Migrator.migrate!(_docsmith_document, from: from, to: to)
    end

    private

    # Finds or creates the shadow Docsmith::Document. Creation locks this
    # record's row so concurrent first saves cannot create two documents.
    def _docsmith_document
      @_docsmith_document ||= Docsmith::Document.find_by(subject: self) || self.class.transaction do
        self.class.unscoped.lock.where(self.class.primary_key => id).pick(self.class.primary_key)
        Docsmith::Document.find_or_create_by!(subject: self) do |doc|
          doc.content_type = self.class.docsmith_resolved_config[:content_type].to_s
          doc.title        = respond_to?(:title) ? title.to_s : self.class.name
        end
      end
    end

    # Reads content from the model via content_extractor or content_field,
    # validates it is a String, then syncs to the shadow document's content column.
    # @return [Boolean] whether the debounce window is still open
    def _sync_docsmith_content!(config = self.class.docsmith_resolved_config)
      raw = if config[:content_extractor]
              config[:content_extractor].call(self)
            else
              public_send(config[:content_field])
            end

      unless raw.nil? || raw.is_a?(String)
        source = config[:content_extractor] ? "content_extractor" : "content_field :#{config[:content_field]}"
        raise Docsmith::InvalidContentField,
          "#{source} must return a String, got #{raw.class}. " \
          "Use content_extractor: ->(record) { ... } for non-string fields."
      end

      doc       = _docsmith_document.reload
      debounced = Docsmith::AutoSave.within_debounce?(doc, config)
      _version_pending_content!(config) unless debounced || doc.content == raw.to_s
      doc.update_column(:content, raw.to_s)
      debounced
    end

    # Versions an edit that was debounced and so exists only in document.content.
    # No-op when that content is already the latest version.
    # ponytail: created_at is the flush time, not the edit time; store the edit
    # time on the document if that gap ever matters.
    def _version_pending_content!(config)
      return if _docsmith_document.last_versioned_at.nil?

      Docsmith::VersionManager.save!(_docsmith_document, author: nil, config: config)
    end

    # Columns are written directly. Anything else (Action Text, store accessors)
    # goes through its setter, with auto-save muted.
    def _write_docsmith_content!(field, content)
      return update_column(field, content) if has_attribute?(field)

      @_docsmith_restoring = true
      public_send("#{field}=", content)
      save!(validate: false)
    ensure
      @_docsmith_restoring = false
    end

    def _docsmith_auto_save_callback
      auto_save_version! unless @_docsmith_restoring
    rescue Docsmith::InvalidContentField
      nil
    end

    # Soft-delete gems run destroy callbacks but keep the row; keep history then.
    def _docsmith_destroy_history
      return if self.class.unscoped.exists?(id)

      Docsmith::Document.where(subject: self).destroy_all
    end
  end
end
