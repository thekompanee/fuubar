# frozen_string_literal: true

require 'rspec/core'
require 'rspec/core/formatters/base_text_formatter'
require 'ruby-progressbar'
require 'fuubar/output'

::RSpec.configuration.add_setting :fuubar_progress_bar_options,   :default => {}
::RSpec.configuration.add_setting :fuubar_auto_refresh,           :default => false
::RSpec.configuration.add_setting :fuubar_output_pending_results, :default => true

# An RSpec formatter that renders a single progress bar for the whole run
# and fails "instantly" by printing each failure as soon as it happens,
# rather than waiting until the run finishes. Enable it via the
# `--format Fuubar` command line flag, the `.rspec` file, or
# `RSpec.configure { |config| config.add_formatter 'Fuubar' }`.
class Fuubar < ::RSpec::Core::Formatters::BaseTextFormatter
  # The bar format used unless overridden via the
  # `fuubar_progress_bar_options` RSpec configuration setting. See the
  # ruby-progressbar documentation for the supported format tokens.
  DEFAULT_PROGRESS_BAR_OPTIONS = { :format => ' %c/%C |%w>%i| %e ' }.freeze

  ::RSpec::Core::Formatters.register self,
                                     :close,
                                     :dump_failures,
                                     :dump_pending,
                                     :example_failed,
                                     :example_passed,
                                     :example_pending,
                                     :message,
                                     :start

  attr_accessor :example_tick_lock,
                :progress,
                :passed_count,
                :pending_count,
                :failed_count

  # Creates a placeholder progress bar so `#progress` always returns a real
  # `ProgressBar::Base`, even for notifications that fire before `#start`
  # does (such as messages logged during RSpec's own startup).
  def initialize(*args)
    super

    self.example_tick_lock = ::Mutex.new
    self.progress = ::ProgressBar.create(
                      DEFAULT_PROGRESS_BAR_OPTIONS.
                        merge(:throttle_rate => continuous_integration? ? 1.0 : nil).
                        merge(:total     => 0,
                              :output    => output,
                              :autostart => false)
    )
  end

  # Replaces the placeholder bar created by `#initialize` with one sized to
  # the actual example count, and resets the passed/pending/failed counters
  # for this run.
  def start(notification)
    progress_bar_options = DEFAULT_PROGRESS_BAR_OPTIONS.
                             merge(:throttle_rate => continuous_integration? ? 1.0 : nil).
                             merge(configuration.fuubar_progress_bar_options).
                             merge(:total     => notification.count,
                                   :output    => output,
                                   :autostart => false)

    self.progress      = ::ProgressBar.create(progress_bar_options)
    self.passed_count  = 0
    self.pending_count = 0
    self.failed_count  = 0

    super

    with_current_color { progress.start }
  end

  # Stops the auto-refresh thread spawned for this run.
  def close(_notification)
    example_tick_thread.kill
  end

  # Counts the example as passed and advances the bar.
  def example_passed(_notification)
    self.passed_count += 1

    increment
  end

  # Counts the example as pending and advances the bar.
  def example_pending(_notification)
    self.pending_count += 1

    increment
  end

  # Counts the example as failed, prints the failure immediately (rather
  # than waiting until the end of the run), then advances the bar.
  def example_failed(notification)
    self.failed_count += 1

    progress.clear

    output.puts notification.fully_formatted(failed_count)
    output.puts

    increment
  end

  # Re-renders the bar in place, e.g. to refresh its ETA while a slow
  # example is still running.
  def example_tick(_notification)
    example_tick_lock.synchronize do
      refresh
    end
  end

  # Returns a `Thread` that ticks the bar once per second while the
  # `fuubar_auto_refresh` RSpec configuration setting is enabled.
  def example_tick_thread
    ::Thread.new do
      loop do
        sleep(1)

        if configuration.fuubar_auto_refresh
          example_tick(notification)
        end
      end
    end
  end

  # Logs a message through the progress bar, so it isn't overwritten by the
  # next redraw, when the bar supports logging; falls back to the default
  # formatter behavior otherwise.
  def message(notification)
    if progress.respond_to? :log
      progress.log(notification.message)
    else
      super
    end
  end

  def dump_failures(_notification)
    #
    # We output each failure as it happens so we don't need to output them en
    # masse at the end of the run.
    #
  end

  # Prints the pending example summary unless the
  # `fuubar_output_pending_results` RSpec configuration setting has been
  # disabled.
  def dump_pending(notification)
    return unless configuration.fuubar_output_pending_results

    super
  end

  # The stream the progress bar writes to, wrapped in a `Fuubar::Output` so
  # bar rendering can be forced on even when the underlying stream isn't a
  # TTY (e.g. under a CI service whose logs still render color/carriage
  # returns correctly).
  def output
    @fuubar_output ||= ::Fuubar::Output.new(super, configuration.tty?) # rubocop:disable Naming/MemoizedInstanceVariableName
  end

  private

  # Advances the bar by one example, drawn in the current status color.
  def increment
    with_current_color { progress.increment }
  end

  # Re-renders the bar in place, drawn in the current status color.
  def refresh
    with_current_color { progress.refresh }
  end

  # Yields with the terminal color set to `#current_color`, resetting it
  # afterwards, when color output is enabled.
  def with_current_color
    output.print "\e[#{color_code_for(current_color)}m" if color_enabled?
    yield
    output.print "\e[0m"                                if color_enabled?
  end

  # Color output is suppressed on CI, since most CI log viewers don't
  # redraw carriage-return-driven output the way an interactive terminal
  # does.
  def color_enabled?
    configuration.color_enabled? && !continuous_integration?
  end

  # The color the bar (and any logged messages) should currently be drawn
  # in, based on whether any examples so far have failed or are pending.
  def current_color
    if failed_count > 0
      configuration.failure_color
    elsif pending_count > 0
      configuration.pending_color
    else
      configuration.success_color
    end
  end

  def color_code_for(*args)
    ::RSpec::Core::Formatters::ConsoleCodes.console_code_for(*args)
  end

  def configuration
    ::RSpec.configuration
  end

  # True when running under a CI service, detected via the
  # `CONTINUOUS_INTEGRATION` environment variable that most CI providers
  # set.
  def continuous_integration?
    @continuous_integration ||= \
      ![nil, '', 'false'].include?(ENV['CONTINUOUS_INTEGRATION'])
  end
end
