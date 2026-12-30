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
      # Configure per-class Docsmith options. All keys optional.
      # Unset keys fall through to global config then gem defaults.
      # @yield block evaluated on a Docsmith::ClassConfig instance
      # @return [Docsmith::ClassConfig]
      def docsmith_config(&block)
        @_docsmith_class_config ||= Docsmith::ClassConfig.new
        @_docsmith_class_config.instance_eval(&block) if block_given?
        @_docsmith_class_config
      end

      # @return [Hash] fully resolved config (read-time resolution)
      def docsmith_resolved_config
        Docsmith::Configuration.resolve(
          @_docsmith_class_config&.settings || {},
          Docsmith.configuration
        )
      end
    end

    # Create a new DocumentVersion snapshot of this record's content.
    # Returns nil if content is identical to the latest version, unless that
    # version is an anonymous auto-save and an author or summary is given.
    # Raises Docsmith::InvalidContentField if content_field returns a non-String
    # and no content_extractor is configured.
    #
    # @param author [Object, nil]
    # @param summary [String, nil]
    # @return [Docsmith::DocumentVersion, nil]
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
    # @param author [Object, nil]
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

    # @param number [Integer] 1-indexed version_number
    # @return [Docsmith::DocumentVersion, nil]
    def version(number)
      _docsmith_document.document_versions.find_by(version_number: number)
    end

    # Restore to a previous version. Creates a new version with the old content.
    # A debounced edit that has no version yet is versioned first, not lost.
    # Never mutates existing versions.
    #
    # @param number [Integer] version_number to restore from
    # @param author [Object, nil]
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

    # Tag a specific version. Names are unique per document.
    # @param number [Integer] version_number to tag
    # @param name [String]
    # @param author [Object, nil]
    # @return [Docsmith::VersionTag]
    def tag_version!(number, name:, author:)
      Docsmith::VersionManager.tag!(
        _docsmith_document, version: number, name: name, author: author)
    end

    # @param tag_name [String]
    # @return [Docsmith::DocumentVersion, nil]
    def tagged_version(tag_name)
      tag = _docsmith_document.version_tags.find_by(name: tag_name)
      tag&.version
    end

    # @param number [Integer] version_number
    # @return [Array<String>] tag names on that version
    def version_tags(number)
      ver = version(number)
      return [] unless ver
      ver.version_tags.pluck(:name)
    end

    # Computes a diff from version N to the current (latest) version.
    #
    # @param version_number [Integer]
    # @return [Docsmith::Diff::Result]
    # @raise [ActiveRecord::RecordNotFound] if version_number does not exist
    def diff_from(version_number)
      doc    = _docsmith_document
      v_from = Docsmith::DocumentVersion.find_by!(document: doc, version_number: version_number)
      v_to   = Docsmith::DocumentVersion.where(document_id: doc.id).order(version_number: :desc).first!
      Docsmith::Diff.between(v_from, v_to)
    end

    # Computes a diff between two named versions.
    #
    # @param from_version [Integer]
    # @param to_version [Integer]
    # @return [Docsmith::Diff::Result]
    # @raise [ActiveRecord::RecordNotFound] if either version does not exist
    def diff_between(from_version, to_version)
      doc    = _docsmith_document
      v_from = Docsmith::DocumentVersion.find_by!(document: doc, version_number: from_version)
      v_to   = Docsmith::DocumentVersion.find_by!(document: doc, version_number: to_version)
      Docsmith::Diff.between(v_from, v_to)
    end

    # Adds a comment to a specific version of this document.
    #
    # @param version [Integer] version_number
    # @param body [String]
    # @param author [Object] polymorphic author
    # @param anchor [Hash, nil] { start_offset:, end_offset: } for inline range comments
    # @param parent [Comments::Comment, nil] parent comment for threading
    # @return [Docsmith::Comments::Comment]
    def add_comment!(version:, body:, author:, anchor: nil, parent: nil)
      Comments::Manager.add!(
        _docsmith_document,
        version_number: version,
        body:           body,
        author:         author,
        anchor:         anchor,
        parent:         parent
      )
    end

    # Returns all comments across all versions of this document.
    #
    # @return [ActiveRecord::Relation<Docsmith::Comments::Comment>]
    def comments
      doc = _docsmith_document
      Comments::Comment.joins(:version)
                       .where(docsmith_versions: { document_id: doc.id })
    end

    # Returns comments on a specific version, optionally filtered by anchor type.
    #
    # @param version [Integer] version_number
    # @param type [Symbol, nil] :document or :range to filter; nil = all
    # @return [ActiveRecord::Relation<Docsmith::Comments::Comment>]
    def comments_on(version:, type: nil)
      doc = _docsmith_document
      dv  = Docsmith::DocumentVersion.find_by!(document: doc, version_number: version)
      rel = Comments::Comment.where(version: dv)
      rel = rel.where(anchor_type: type.to_s) if type
      rel
    end

    # Returns all unresolved comments across all versions.
    #
    # @return [ActiveRecord::Relation<Docsmith::Comments::Comment>]
    def unresolved_comments
      comments.merge(Comments::Comment.unresolved)
    end

    # Migrates top-level comments from one version to another.
    #
    # @param from [Integer] source version_number
    # @param to [Integer] target version_number
    # @return [void]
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
