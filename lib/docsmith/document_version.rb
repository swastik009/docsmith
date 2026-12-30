# frozen_string_literal: true

module Docsmith
  # Immutable snapshot. Not named Version because version.rb holds Docsmith::VERSION.
  class DocumentVersion < ActiveRecord::Base
    self.table_name = "docsmith_versions"

    belongs_to :document,
               class_name:  "Docsmith::Document",
               foreign_key: :document_id
    belongs_to :author, polymorphic: true, optional: true
    has_many   :version_tags,
               class_name:  "Docsmith::VersionTag",
               foreign_key: :version_id,
               dependent:   :destroy
    has_many :comments,
             class_name:  "Docsmith::Comments::Comment",
             foreign_key: :version_id,
             dependent:   :destroy

    validates :version_number, presence: true,
              uniqueness: { scope: :document_id }
    validates :content,      exclusion: { in: [nil], message: :blank }
    validates :content_type, presence: true,
              inclusion: { in: %w[html markdown json] }

    before_update :_reject_snapshot_changes

    # @return [Docsmith::DocumentVersion, nil]
    def previous_version
      document.document_versions
              .where("version_number < ?", version_number)
              .last
    end

    # @param format [Symbol] :html or :json
    # @param options [Hash] passed to the renderer
    # @return [String]
    def render(format, **options)
      case format.to_sym
      when :html then Rendering::HtmlRenderer.new.render(self, **options)
      when :json then Rendering::JsonRenderer.new.render(self, **options)
      else raise ArgumentError, "Unknown render format: #{format}. Supported: :html, :json"
      end
    end

    # The render(:json) envelope as a Hash. Not as_json, which would change what
    # `render json: @version` returns in existing apps.
    #
    # @param options [Hash] :include_parsed adds "data" with the parsed document
    # @return [Hash]
    # @raise [Docsmith::InvalidJsonContent] if :include_parsed is set and content does not parse
    def export(**options)
      Rendering::JsonRenderer.new.to_h(self, **options)
    end

    private

    # Guards the ActiveRecord path only; update_column and raw SQL still bypass it.
    def _reject_snapshot_changes
      frozen = changed - %w[change_summary metadata]
      raise ActiveRecord::ReadOnlyRecord, "Versions are immutable (tried to change #{frozen.join(', ')})" if frozen.any?
    end
  end
end
