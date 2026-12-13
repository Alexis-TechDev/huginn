module LeadIntelligence
  class Source < ActiveRecord::Base
    self.table_name = 'lead_intelligence_sources'
    belongs_to :user
    belongs_to :business_record, class_name: 'LeadIntelligence::Business', foreign_key: :business, primary_key: :key, optional: true
    validates :business_record, presence: true, unless: -> { Lead::BUSINESSES.include?(business) }
    validates :name, :feed_url, presence: true
    validate :public_https_url

    def self.https_url(value)
      uri = URI.parse(value.to_s)
      return uri if uri.is_a?(URI::HTTPS) && uri.hostname.present? && !uri.userinfo && !uri.fragment

      nil
    rescue URI::InvalidURIError
      nil
    end

    private

    def public_https_url
      return if feed_url.blank? || self.class.https_url(feed_url)

      errors.add(:feed_url, 'must be a public HTTPS URL without credentials or a fragment')
    end
  end
end
