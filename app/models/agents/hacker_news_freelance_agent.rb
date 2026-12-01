module Agents
  class HackerNewsFreelanceAgent < Agent
    include WebRequestConcern

    cannot_receive_events!
    default_schedule 'every_1d'

    API_URL = 'https://hacker-news.firebaseio.com/v0/item'.freeze
    THREAD_TITLE = /\AAsk HN: Freelancer\? Seeking freelancer\?/i
    BUYER_HEADER = /\ASEEKING FREELANCER\b/i

    description <<~MD
      Read the official Hacker News API for the configured monthly "Freelancer?
      Seeking freelancer?" thread. Emit only recent top-level SEEKING FREELANCER
      comments, with their original permalink, public handle, and timestamp.
      Set thread_id to the official monthly thread ID and update it when the
      month changes. Link the source to a Lead Discovery Agent. The agent logs
      poll health even when the thread has no buyer posts.
    MD

    def default_options
      {
        'thread_id' => '', 'max_comments' => 50, 'max_age_days' => 30,
        'expected_check_interval_hours' => 30, 'disable_redirect_follow' => true
      }
    end

    def validate_options
      { 'thread_id' => 1..2_147_483_647, 'max_comments' => 1..100,
        'max_age_days' => 1..60, 'expected_check_interval_hours' => 1..168 }.each do |key, allowed|
        value = options[key].to_s
        errors.add(:base, "#{key} must be an integer in #{allowed}") unless value.match?(/\A\d+\z/) && allowed.cover?(value.to_i)
      end
    end

    def parse_body?
      true
    end

    def working?
      return false unless memory['last_success_at'] && memory['last_status'] == 'ok'

      Time.iso8601(memory['last_success_at']) >= options['expected_check_interval_hours'].to_i.hours.ago
    end

    def check
      thread_id = options.fetch('thread_id').to_i
      thread = fetch_item(thread_id)
      unless thread && thread['type'] == 'story' && thread['title'].to_s.match?(THREAD_TITLE) && !thread['dead'] && !thread['deleted']
        raise SourceError, 'configured item is not a public freelance thread'
      end

      # Hacker News delivers comment IDs in ranking order. Moderated comments
      # can dominate the tail, so check the highest-ranked entries first.
      ids = Array(thread['kids']).select { |id| id.is_a?(Integer) }.first(options.fetch('max_comments').to_i)
      oldest = options.fetch('max_age_days').to_i.days.ago.to_i
      seen = Array(memory['emitted_ids']).map(&:to_i)
      counts = Hash.new(0)
      ids.each do |id|
        comment = fetch_item(id)
        unless comment && comment['type'] == 'comment' && comment['parent'] == thread_id &&
            !comment['dead'] && !comment['deleted'] && comment['time'].is_a?(Integer) && comment['time'] >= oldest
          counts[:skipped] += 1
          next
        end

        text = Loofah.fragment(comment['text'].to_s.first(30_000)).scrub!(:prune).to_text.squish
        unless text.match?(BUYER_HEADER)
          counts[:non_buyer] += 1
          next
        end
        counts[:buyer] += 1
        next if seen.include?(id)

        create_event payload: {
          url: "https://news.ycombinator.com/item?id=#{id}", content: text,
          author: comment['by'], date_published: Time.at(comment['time']).utc.iso8601
        }
        seen << id
        memory['emitted_ids'] = seen.last(300)
        counts[:emitted] += 1
      end
      memory['last_success_at'] = Time.current.iso8601
      memory['counts'] = {'scanned'=>ids.size,'rejected'=>counts[:non_buyer]+counts[:skipped],'emitted'=>counts[:emitted]}
      memory['last_status'] = 'ok'
      log "HN freelance poll: #{ids.size} checked, #{counts[:buyer]} buyer posts, #{counts[:non_buyer]} non-buyers, #{counts[:skipped]} skipped, #{counts[:emitted]} new events"
    rescue SourceError, Faraday::Error => exception
      memory['last_status'] = 'error'
      message = exception.is_a?(SourceError) ? exception.message : exception.class.name
      error "HN freelance poll failed: #{message}"
    end

    private

    class SourceError < StandardError; end

    def fetch_item(id)
      response = faraday.get("#{API_URL}/#{id}.json")
      raise SourceError, "official API returned HTTP #{response.status}" unless response.success?
      return if response.body.nil?
      raise SourceError, 'official API returned an unexpected response' unless response.body.is_a?(Hash)

      response.body
    end
  end
end
