module LeadIntelligence
  # All edges are constructed here. Never follow a Graph-provided next URL.
  class FacebookReader
    GRAPH = 'https://graph.facebook.com/v27.0'
    ID = /\A\d{1,25}(?:_\d{1,25})?\z/
    LINK = %r{\Ahttps://(?:www\.|m\.)?facebook\.com/}
    FIELDS = 'id,message,created_time,from{id,name},permalink_url'
    def initialize(page, read)
      @page, @read = page, read
    end

    def each(surface, counts: nil, &consume)
      raise IOError, 'Token does not belong to configured Page' unless @read.call("#{GRAPH}/me", {fields:'id'})['id'] == @page
      if surface == 'facebook_page'
        rows("#{@page}/feed", FIELDS, 50).each { |post| consume.call(*candidate(post, 'post', post)) }
      elsif surface == 'facebook_comments'
        checked = false
        reply_edges = 0
        rows("#{@page}/posts", 'id,permalink_url', 20).each do |post|
          next unless valid_id?(post['id']) && post['permalink_url'].to_s.match?(LINK)
          checked = true
          comments = rows("#{post['id']}/comments", FIELDS + ',comment_count', 50, filter:'toplevel')
          if counts
            counts['posts_inspected'] += 1
            counts['comments_retrieved'] += comments.size
          end
          comments.each do |comment|
            consume.call(*candidate(comment, 'comment', post))
            next unless valid_id?(comment['id']) && comment['comment_count'].to_i.positive?
            next if reply_edges >= 20
            reply_edges += 1
            replies = rows("#{comment['id']}/comments", FIELDS, 50)
            counts['replies_retrieved'] += replies.size if counts
            replies.each do |reply|
              consume.call(*candidate(reply, 'reply', post, comment['id']))
            end
          end
        end
        raise IOError, 'No eligible owned post to verify comment access' unless checked
      else
        raise IOError, 'Unsupported Facebook surface'
      end
    end

    private

    def valid_id?(id)
      id.is_a?(String) && ID.match?(id)
    end

    def rows(edge, fields, limit, **params)
      data = @read.call("#{GRAPH}/#{edge}", params.merge(fields:fields,limit:limit))['data']
      raise IOError, 'Unexpected Facebook response' unless data.is_a?(Array) && data.all? { |row| row.is_a?(Hash) }
      data.first(limit)
    end

    def candidate(row, kind, post, parent = nil)
      url = row['permalink_url'].to_s
      author = row.dig('from','id')
      return [nil] unless valid_id?(row['id']) && author.present? && author != @page && url.match?(LINK) && row['message'].present?
      return [nil] if kind != 'post' && url == post['permalink_url']
      context = {'platform'=>'facebook','type'=>kind,'object_id'=>row['id'],'page_id'=>@page,
                 'post_id'=>post['id'],'post_url'=>post['permalink_url'],'parent_comment_id'=>parent,
                 'discovered_at'=>Time.current.iso8601}.compact
      [{url:url,content:row['message'],published_at:row['created_time'],author:row.dig('from','name')}, context]
    end
  end
end
