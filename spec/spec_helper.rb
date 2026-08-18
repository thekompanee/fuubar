# frozen_string_literal: true

begin
  require 'simplecov'

  SimpleCov.start do
    add_filter '/spec/'
  end
rescue LoadError
  # SimpleCov is only bundled in the :test group of gemfiles/v4/Gemfile, so
  # older gemfiles (used to test legacy Rubies in CI) run without coverage.
end
