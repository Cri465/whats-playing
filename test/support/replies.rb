# Wraps the app for browser tests, which can hold, fail or cut off chosen replies.
# A pattern is matched against a path with its query: a String must be all of it, a
# Regexp any part. When several rules match, the last one given counts.
class Replies
  GIVES_UP_AFTER = 10 # seconds

  @lock = Mutex.new
  @changed = ConditionVariable.new
  @requests = []
  @holds = [] # each a pattern, and whether it's held
  @faults = [] # each a pattern, and a status or :cut_off
  @waiting = Set.new.compare_by_identity # paths, as several may be the same

  class << self
    def hold(pattern) = change { @holds << [ pattern, true ] }

    # Lets matching requests go, those still to come too. With no pattern, all of them.
    def release(pattern = nil) = change { pattern ? @holds << [ pattern, false ] : @holds.clear }

    def fail(pattern, status: 500) = change { @faults << [ pattern, status ] }

    # Sends the headers and half the body, then drops the connection.
    def cut_off(pattern) = change { @faults << [ pattern, :cut_off ] }

    # Forgets the rules given with this same pattern.
    def clear(pattern) = change { [ @holds, @faults ].each { |rules| rules.reject! { |given, _| given == pattern } } }

    # The paths asked for, with their queries, in order. Held ones are included.
    def requests = @lock.synchronize { @requests.dup }

    def reset = change { [ @holds, @faults, @requests ].each(&:clear) }

    # Notes a request and keeps it while it's held. Returns its fault, if it has one.
    def admit(path)
      @lock.synchronize do
        @requests << path
        wait(path) if rule(@holds, path)
        rule(@faults, path)
      end
    end

    private

    def change
      @lock.synchronize do
        yield
        @waiting.select! { |path| rule(@holds, path) }
        @changed.broadcast
      end
      nil
    end

    def rule(rules, path) = rules.reverse.find { |pattern, _| pattern === path }&.last

    # Not by Time, which the tests stop.
    def wait(path)
      gives_up_at = now + GIVES_UP_AFTER
      @waiting << path
      @changed.wait(@lock, gives_up_at - now) while @waiting.include?(path) && now < gives_up_at
      @waiting.delete(path)
    end

    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  def initialize(app)
    @app = app
  end

  # Chrome goes by its own clock, which the tests can't stop, and corrects it by the
  # date on a reply. Without the test's date it would drop a cookie that has run out by today.
  def call(env)
    status, headers, body = reply(env)
    [ status, headers.merge("date" => Time.now.httpdate), body ]
  end

  private

  def reply(env)
    fault = self.class.admit(Rack::Request.new(env).fullpath)
    case fault
    when nil then @app.call(env)
    # Without these the reply can be "not modified", which has no body to cut.
    when :cut_off then cut_off(*@app.call(env.except("HTTP_IF_NONE_MATCH", "HTTP_IF_MODIFIED_SINCE")))
    else [ fault, { "content-type" => "text/html" }, [ "<h1>#{fault} #{Rack::Utils::HTTP_STATUS_CODES[fault]}</h1>" ] ]
    end
  end

  def cut_off(status, headers, body)
    whole = +""
    body.each { |part| whole << part }
    body.close if body.respond_to?(:close)
    send_half = lambda do |connection|
      connection.write(whole.byteslice(0, whole.bytesize / 2))
      connection.close
    end
    [ status, headers.merge("content-length" => whole.bytesize.to_s), send_half ]
  end
end
