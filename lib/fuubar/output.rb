# frozen_string_literal: true

require 'delegate'

class Fuubar < ::RSpec::Core::Formatters::BaseTextFormatter
# Delegates to an output stream, optionally reporting itself as a TTY
# regardless of whether the wrapped stream actually is one. This lets
# `Fuubar` render its progress bar with color and carriage-return redraws
# on services (like most CI providers) whose log stream isn't a real TTY
# but still displays that output correctly.
class Output < ::Delegator
  # `output` is the stream to delegate to. `force_tty`, when true, makes
  # `#tty?` always return true regardless of whether `output` is one.
  def initialize(output, force_tty = false) # rubocop:disable Style/OptionalBooleanParameter, Lint/MissingSuper
    @raw_output = output
    @force_tty  = force_tty
  end

  # Required by `Delegator`: the object method calls are delegated to.
  def __getobj__
    @raw_output
  end

  # True when `force_tty` was passed to `#initialize`, or when the wrapped
  # stream is itself a TTY.
  def tty?
    @force_tty || @raw_output.tty?
  end
end
end
