# frozen_string_literal: true

require "docsmith"
require "rails-html-sanitizer"

class User < ActiveRecord::Base; end

class Article < ActiveRecord::Base
  include Docsmith::Versionable

  docsmith_config do
    content_field :body
    content_type  :markdown
    auto_save     false   # manual control in the demo
  end
end

# An HTML-content document, used by /pages to demonstrate html_sanitizer.
class Page < ActiveRecord::Base
  include Docsmith::Versionable

  docsmith_config do
    content_field :body
    content_type  :html
    auto_save     false
  end
end

# Rails apps already have this through ActionView; the demo installs it separately.
SAFE_LIST_SANITIZER = Rails::HTML5::SafeListSanitizer.new

Docsmith.configure do |config|
  config.html_sanitizer = ->(html) { SAFE_LIST_SANITIZER.sanitize(html) }
end
