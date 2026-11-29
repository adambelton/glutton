# Run using bin/ci

CI.run do
  step "Security: No ignored files tracked", "bin/check-ignored-files"
  next unless success?

  step "Setup", "bin/setup --skip-server"

  step "Style: Ruby", "bin/rubocop"

  step "Security: Gem audit", "bin/bundler-audit check --update"
  step "Security: Importmap vulnerability audit", "bin/importmap audit"
  step "Security: Brakeman code analysis", "bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error"
  step "Autoloading: Rails", "bin/rails zeitwerk:check RAILS_ENV=test"
  step "Tests: Rails", "bin/rails test"
  step "Tests: Browser", "bin/rails test:system"
end
