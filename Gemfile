# frozen_string_literal: true

source "https://rubygems.org"

gemspec

gem "rake", "~> 13.0"
gem "irb"

# CI matrix
if (rails = ENV["RAILS_VERSION"])
  gem "activerecord", "~> #{rails}.0"
  gem "sqlite3", rails.to_f < 7.2 ? "~> 1.4" : ">= 2.1"
end
gem "pg" if ENV["DATABASE_URL"].to_s.start_with?("postgres")
