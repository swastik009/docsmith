# frozen_string_literal: true

module Docsmith
  # Service object for all version lifecycle operations.
  # The Versionable mixin delegates here after resolving the shadow document.
  # Always receives a Docsmith::Document instance.
  module VersionManager
    # Snapshot document.content as a new version.
    #
    # Returns nil if the content matches the latest version, unless that version
    # is an anonymous auto-save and this call supplies an author or summary.
    #
    # @param document [Docsmith::Document]
    # @param author [Object, nil]
    # @param summary [String, nil]
    # @param config [Hash] resolved config
    # @return [Docsmith::DocumentVersion, nil]
    def self.save!(document, author:, summary: nil, config: nil)
      content = document.content.to_s
      version = create_version!(document, content: content, author: author, summary: summary, config: config) do |latest|
        anonymous = latest && latest.author_id.nil? && latest.change_summary.nil?
        latest&.content == content && !(anonymous && (author || summary))
      end
      return unless version

      notify(:version_created, document, version, author)
      version
    end

    # Restore a previous version by creating a new version with its content.
    # Fires :version_restored (not :version_created). Never mutates existing versions.
    #
    # @param document [Docsmith::Document]
    # @param version [Integer] version_number to restore from
    # @param author [Object, nil]
    # @param config [Hash] resolved config
    # @return [Docsmith::DocumentVersion] the new version
    # @raise [Docsmith::VersionNotFound]
    def self.restore!(document, version:, author:, config: nil)
      from_version = document.document_versions.find_by(version_number: version)
      raise VersionNotFound, "Version #{version} not found on this document" unless from_version

      new_version = create_version!(document, content: from_version.content, author: author,
                                              summary: "Restored from v#{version}", config: config)

      notify(:version_restored, document, new_version, author, from_version: from_version)
      new_version
    end

    # Tag a specific version with a name unique to this document.
    #
    # @param document [Docsmith::Document]
    # @param version [Integer] version_number to tag
    # @param name [String] unique per document
    # @param author [Object, nil]
    # @return [Docsmith::VersionTag]
    # @raise [Docsmith::VersionNotFound]
    # @raise [Docsmith::TagAlreadyExists]
    def self.tag!(document, version:, name:, author:)
      version_record = document.document_versions.find_by(version_number: version)
      raise VersionNotFound, "Version #{version} not found on this document" unless version_record

      if VersionTag.exists?(document_id: document.id, name: name)
        raise TagAlreadyExists, "Tag '#{name}' already exists on this document"
      end

      tag = VersionTag.create!(
        document: document,
        version:  version_record,
        name:     name,
        author:   author
      )

      notify(:version_tagged, document, version_record, author, tag_name: name)

      tag
    end

    # The only place versions are created. The document row lock serializes
    # writers; `latest` is read with a lock too, so MySQL's REPEATABLE READ
    # cannot serve a stale one. The savepoint undoes everything if pruning raises.
    #
    # @yieldparam latest [Docsmith::DocumentVersion, nil]
    # @yieldreturn [Boolean] true to skip creating a version
    def self.create_version!(document, content:, author:, summary:, config:)
      config ||= Configuration.resolve({}, Docsmith.configuration)

      DocumentVersion.transaction(requires_new: true) do
        count  = Document.lock.where(id: document.id).pick(:versions_count).to_i
        latest = DocumentVersion.lock.where(document_id: document.id).order(version_number: :desc).first
        next if block_given? && yield(latest)

        version = DocumentVersion.create!(
          document:       document,
          version_number: (latest&.version_number || 0) + 1,
          content:        content,
          content_type:   document.content_type,
          author:         author,
          change_summary: summary,
          metadata:       {}
        )
        count += 1
        count -= prune!(version, count, config[:max_versions]) if config[:max_versions]
        document.update_columns(content: content, versions_count: count, last_versioned_at: Time.current)
        version
      end
    end
    private_class_method :create_version!

    # @return [Integer] number of versions removed
    def self.prune!(new_version, count, max)
      return 0 if count <= max

      tagged_ids = VersionTag.where(document_id: new_version.document_id).select(:version_id)
      stale      = DocumentVersion.where(document_id: new_version.document_id)
                                  .where.not(id: tagged_ids)
                                  .where.not(id: new_version.id)
                                  .order(:version_number).limit(count - max).to_a
      if stale.empty?
        raise MaxVersionsExceeded,
          "All #{count - 1} existing versions are tagged. Cannot prune to stay within " \
          "max_versions: #{max}. Remove a tag or increase max_versions."
      end

      stale.each(&:destroy!).size
    end
    private_class_method :prune!

    def self.notify(event, document, version, author, **extra)
      Events::Notifier.instrument(event, record: document.subject || document,
        document: document, version: version, author: author, **extra)
    end
    private_class_method :notify
  end
end
