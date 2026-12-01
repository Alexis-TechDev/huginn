class Seeder
  def self.seed
    # Historical migrations load User before the final columns exist.
    User.reset_column_information
    if User.any?
      puts "At least one User already exists, not seeding."
      exit
    end

    password = ENV['SEED_PASSWORD'].presence
    generated_password = password.nil?
    password ||= SecureRandom.base58(16)

    user = User.find_or_initialize_by(:email => ENV['SEED_EMAIL'].presence || "admin@example.com")
    user.username = ENV['SEED_USERNAME'].presence || "admin"
    user.password = password
    user.password_confirmation = password
    user.invitation_code = User::INVITATION_CODES.first
    user.admin = true
    user.save!

    businesses = [
      { key: 'devforge', name: 'DFS DevForge', category: 'technology services' },
      { key: 'properties', name: 'Alexis Prime Properties', category: 'real estate consultancy' }
    ]
    businesses.each do |attributes|
      business = LeadIntelligence::Business.find_or_create_by!(key: attributes[:key]) do |record|
        record.assign_attributes(attributes)
      end
      LeadIntelligence::Membership.find_or_create_by!(user: user, business: business) do |membership|
        membership.role = 'owner'
      end
    end

    if generated_password
      puts "Created the admin user '#{user.username}' with a generated password: #{password}"
      puts "Set SEED_PASSWORD to choose the password yourself."
    end

    if DefaultScenarioImporter.seed(user)
      puts "In order to use the WeatherAgent you need an Weather Data API key from Pirate Weather https://pirate-weather.apiable.io/products/weather-data."
      puts "Sign up for one and then change the value of api_key: your-key in your seeded WeatherAgent."
      puts "See the Huginn Wiki for more Agent examples!  https://github.com/huginn/huginn/wiki"
    else
      raise('Unable to import the default scenario')
    end
  end
end
