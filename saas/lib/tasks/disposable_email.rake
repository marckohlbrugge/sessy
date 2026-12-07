namespace :saas do
  namespace :disposable_email do
    desc "Refresh the vendored disposable-email domain list from disposable.github.io"
    task :download do
      domains = Net::HTTP.get(URI("https://disposable.github.io/disposable-email-domains/domains.txt")).split("\n").map(&:strip)
      domains = domains.grep(/\A[a-z0-9.-]+\.[a-z]{2,}\z/).uniq.sort

      path = File.expand_path("../../data/disposable_email_domains.txt", __dir__)
      File.write(path, domains.join("\n") + "\n")
      puts "Wrote #{domains.size} domains to #{path}"
    end
  end
end
