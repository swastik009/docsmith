# frozen_string_literal: true

require "active_record"
require "sqlite3"
require "erb"

DB_PATH = File.expand_path("../docsmith_demo.sqlite3", __dir__)

ActiveRecord::Base.establish_connection(adapter: "sqlite3", database: DB_PATH)

ActiveRecord::Schema.define do
  create_table :articles, if_not_exists: true do |t|
    t.string :title, null: false
    t.text   :body
    t.timestamps
  end

  create_table :pages, if_not_exists: true do |t|
    t.string :title, null: false
    t.text   :body
    t.timestamps
  end

  create_table :users, if_not_exists: true do |t|
    t.string :name, null: false
    t.timestamps
  end
end

# The same migration `rails generate docsmith:install` writes.
unless ActiveRecord::Base.connection.table_exists?(:docsmith_documents)
  json_column_type = "json"
  template = File.expand_path("../../lib/generators/docsmith/install/templates/create_docsmith_tables.rb.erb", __dir__)
  eval ERB.new(File.read(template)).result(binding)
  CreateDocsmithTables.migrate(:up)
end

# Seed a default user so we always have an author
class User < ActiveRecord::Base; end
User.find_or_create_by!(name: "Demo User")
