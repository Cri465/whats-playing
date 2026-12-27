# After each test Capybara clears every site's data at once, by asking for the origin
# "*". Chrome 159 refuses that, so ask for the test server, the only site there is.
# Remove this once Capybara (3.40 here) no longer sends "*".
module ChromeReset
  def execute_cdp(command, params = {})
    params = params.merge(origin: Capybara.current_session.server_url) if params[:origin] == "*"
    super(command, params)
  end
end

Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeReset)
