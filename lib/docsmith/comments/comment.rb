# frozen_string_literal: true

module Docsmith
  module Comments
    # A note on a version, or on a range of its text. Replies are nested through parent.
    class Comment < ActiveRecord::Base
      self.table_name = "docsmith_comments"

      belongs_to :version,     class_name: "Docsmith::DocumentVersion", foreign_key: :version_id
      belongs_to :author,      polymorphic: true, optional: true
      belongs_to :parent,      class_name: "Docsmith::Comments::Comment", optional: true
      belongs_to :resolved_by, polymorphic: true, optional: true
      has_many   :replies,     class_name: "Docsmith::Comments::Comment",
                               foreign_key: :parent_id, dependent: :destroy

      validates :body,        presence: true
      validates :anchor_type, inclusion: { in: %w[document range] }

      scope :top_level,      -> { where(parent_id: nil) }
      scope :unresolved,     -> { where(resolved: false) }
      scope :document_level, -> { where(anchor_type: "document") }
      scope :range_anchored, -> { where(anchor_type: "range") }
    end
  end
end
