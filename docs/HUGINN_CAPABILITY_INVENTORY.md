# Huginn capability inventory — Phase 3F

Every Ruby file under app/models/agents is inventoried below. Categories are conservative source triage, not proof that an integration works or has credentials. No agents were executed for this inventory.

Future AI-controlled agent allowlist: **empty**. Do not expose generic agent CRUD, credentials, services, receive/check/run, shell, script, URL fetch, publishing, scheduler or proxy tools. Deny unknown capabilities and changes of business identity. Later approved read-only wrappers must infer business from service identity, enforce existing membership, scope data and targets, and never accept model-provided authority.

Logged-in Huginn owners are trusted by upstream SECURITY.md. Owner-scoped Agents APIs do not implement DFS business-scoped AI capabilities. Smokescreen/OUTBOUND_PROXY is a network layer, not a consent or approval gateway. Non-HTTP protocols require firewall restrictions. Internal alerts remain outside prospect emergency stops.

| Agent source | Capability class | Future AI access |
|---|---|---|
| aftership_agent.rb | network read/integration | Deny until separately reviewed wrapper |
| attribute_difference_agent.rb | event transformation/state | Deny until separately reviewed wrapper |
| change_detector_agent.rb | network read/integration | Deny until separately reviewed wrapper |
| commander_agent.rb | scheduler/control | Deny until separately reviewed wrapper |
| csv_agent.rb | network read/integration | Deny until separately reviewed wrapper |
| customer_source_agent.rb | DFS collector/CRM | Deny until separately reviewed wrapper |
| data_output_agent.rb | public ingress/egress | Deny until separately reviewed wrapper |
| de_duplication_agent.rb | event transformation/state | Deny until separately reviewed wrapper |
| delay_agent.rb | event transformation/state | Deny until separately reviewed wrapper |
| digest_agent.rb | network read/integration | Deny until separately reviewed wrapper |
| dropbox_file_url_agent.rb | mail/storage | Deny until separately reviewed wrapper |
| dropbox_watch_agent.rb | mail/storage | Deny until separately reviewed wrapper |
| email_agent.rb | messaging/publishing | Deny until separately reviewed wrapper |
| email_digest_agent.rb | messaging/publishing | Deny until separately reviewed wrapper |
| event_formatting_agent.rb | network read/integration | Deny until separately reviewed wrapper |
| evernote_agent.rb | messaging/publishing | Deny until separately reviewed wrapper |
| ftpsite_agent.rb | mail/storage | Deny until separately reviewed wrapper |
| gap_detector_agent.rb | network read/integration | Deny until separately reviewed wrapper |
| google_calendar_publish_agent.rb | messaging/publishing | Deny until separately reviewed wrapper |
| google_translation_agent.rb | AI provider | Deny until separately reviewed wrapper |
| hacker_news_freelance_agent.rb | DFS collector/CRM | Deny until separately reviewed wrapper |
| hipchat_agent.rb | messaging/publishing | Deny until separately reviewed wrapper |
| http_status_agent.rb | network read/integration | Deny until separately reviewed wrapper |
| imap_folder_agent.rb | mail/storage | Deny until separately reviewed wrapper |
| jabber_agent.rb | messaging/publishing | Deny until separately reviewed wrapper |
| java_script_agent.rb | code/HTTP execution | Deny until separately reviewed wrapper |
| jira_agent.rb | messaging/publishing | Deny until separately reviewed wrapper |
| jq_agent.rb | code/HTTP execution | Deny until separately reviewed wrapper |
| json_parse_agent.rb | network read/integration | Deny until separately reviewed wrapper |
| key_value_store_agent.rb | event transformation/state | Deny until separately reviewed wrapper |
| lead_discovery_agent.rb | DFS collector/CRM | Deny until separately reviewed wrapper |
| lead_follow_up_agent.rb | DFS collector/CRM | Deny until separately reviewed wrapper |
| liquid_output_agent.rb | public ingress/egress | Deny until separately reviewed wrapper |
| local_file_agent.rb | process/files | Deny until separately reviewed wrapper |
| manual_event_agent.rb | event transformation/state | Deny until separately reviewed wrapper |
| mqtt_agent.rb | messaging/publishing | Deny until separately reviewed wrapper |
| nigeria_development_notice_agent.rb | DFS collector/CRM | Deny until separately reviewed wrapper |
| openai_image_generation_agent.rb | AI provider | Deny until separately reviewed wrapper |
| openai_llm_agent.rb | AI provider | Deny until separately reviewed wrapper |
| openai_speech_agent.rb | AI provider | Deny until separately reviewed wrapper |
| openai_video_generation_agent.rb | AI provider | Deny until separately reviewed wrapper |
| pdf_info_agent.rb | process/files | Deny until separately reviewed wrapper |
| peak_detector_agent.rb | network read/integration | Deny until separately reviewed wrapper |
| phantom_js_cloud_agent.rb | network read/integration | Deny until separately reviewed wrapper |
| post_agent.rb | code/HTTP execution | Deny until separately reviewed wrapper |
| public_transport_agent.rb | network read/integration | Deny until separately reviewed wrapper |
| pushbullet_agent.rb | messaging/publishing | Deny until separately reviewed wrapper |
| pushover_agent.rb | messaging/publishing | Deny until separately reviewed wrapper |
| raindrop_bookmarks_agent.rb | network read/integration | Deny until separately reviewed wrapper |
| raindrop_publish_agent.rb | messaging/publishing | Deny until separately reviewed wrapper |
| read_file_agent.rb | process/files | Deny until separately reviewed wrapper |
| rss_agent.rb | network read/integration | Deny until separately reviewed wrapper |
| s3_agent.rb | mail/storage | Deny until separately reviewed wrapper |
| scheduler_agent.rb | scheduler/control | Deny until separately reviewed wrapper |
| sentiment_agent.rb | AI provider | Deny until separately reviewed wrapper |
| shell_command_agent.rb | process/files | Deny until separately reviewed wrapper |
| slack_agent.rb | messaging/publishing | Deny until separately reviewed wrapper |
| stubhub_agent.rb | network read/integration | Deny until separately reviewed wrapper |
| telegram_agent.rb | messaging/publishing | Deny until separately reviewed wrapper |
| threads_publish_agent.rb | messaging/publishing | Deny until separately reviewed wrapper |
| threads_user_agent.rb | network read/integration | Deny until separately reviewed wrapper |
| trigger_agent.rb | network read/integration | Deny until separately reviewed wrapper |
| tumblr_likes_agent.rb | event transformation/state | Deny until separately reviewed wrapper |
| tumblr_publish_agent.rb | messaging/publishing | Deny until separately reviewed wrapper |
| twilio_agent.rb | messaging/publishing | Deny until separately reviewed wrapper |
| twilio_receive_text_agent.rb | public ingress/egress | Deny until separately reviewed wrapper |
| twitter_action_agent.rb | messaging/publishing | Deny until separately reviewed wrapper |
| twitter_favorites.rb | network read/integration | Deny until separately reviewed wrapper |
| twitter_publish_agent.rb | messaging/publishing | Deny until separately reviewed wrapper |
| twitter_search_agent.rb | network read/integration | Deny until separately reviewed wrapper |
| twitter_stream_agent.rb | network read/integration | Deny until separately reviewed wrapper |
| twitter_user_agent.rb | network read/integration | Deny until separately reviewed wrapper |
| user_location_agent.rb | public ingress/egress | Deny until separately reviewed wrapper |
| weather_agent.rb | network read/integration | Deny until separately reviewed wrapper |
| webhook_agent.rb | public ingress/egress | Deny until separately reviewed wrapper |
| website_agent.rb | network read/integration | Deny until separately reviewed wrapper |
| weibo_publish_agent.rb | messaging/publishing | Deny until separately reviewed wrapper |
| weibo_user_agent.rb | network read/integration | Deny until separately reviewed wrapper |
| witai_agent.rb | AI provider | Deny until separately reviewed wrapper |
| world_bank_property_agent.rb | DFS collector/CRM | Deny until separately reviewed wrapper |
