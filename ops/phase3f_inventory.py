"""Non-executing capability inventory and redacted tracked-source secret triage."""
import collections, json, re, subprocess
from pathlib import Path
root=Path(__file__).resolve().parents[1]
agents=sorted((root/'app/models/agents').glob('*.rb'))
groups={
 'process/files':{'shell_command_agent','local_file_agent','read_file_agent','pdf_info_agent'},
 'code/HTTP execution':{'java_script_agent','post_agent','jq_agent'},
 'messaging/publishing':{'email_agent','email_digest_agent','telegram_agent','slack_agent','hipchat_agent','jabber_agent','twilio_agent','threads_publish_agent','twitter_action_agent','twitter_publish_agent','weibo_publish_agent','tumblr_publish_agent','google_calendar_publish_agent','raindrop_publish_agent','pushbullet_agent','pushover_agent','mqtt_agent','evernote_agent','jira_agent'},
 'mail/storage':{'imap_folder_agent','s3_agent','ftpsite_agent','dropbox_file_url_agent','dropbox_watch_agent'},
 'public ingress/egress':{'webhook_agent','data_output_agent','liquid_output_agent','twilio_receive_text_agent','user_location_agent'},
 'scheduler/control':{'commander_agent','scheduler_agent'},
 'DFS collector/CRM':{'customer_source_agent','lead_discovery_agent','lead_follow_up_agent','hacker_news_freelance_agent','nigeria_development_notice_agent','world_bank_property_agent'},
 'AI provider':{'openai_llm_agent','openai_image_generation_agent','openai_speech_agent','openai_video_generation_agent','sentiment_agent','witai_agent','google_translation_agent'}
}
rows=[]
for path in agents:
    group=next((g for g,names in groups.items() if path.stem in names),None)
    source=path.read_text(encoding='utf-8')
    if not group:
        group='network read/integration' if re.search(r'include WebRequest|faraday|HTTParty|https?://|Twitter|request\(',source) else 'event transformation/state'
    rows.append((path.name,group))
lines=['# Huginn capability inventory — Phase 3F','',
 'Every Ruby file under app/models/agents is inventoried below. Categories are conservative source triage, not proof that an integration works or has credentials. No agents were executed for this inventory.',
 '',
 'Future AI-controlled agent allowlist: **empty**. Do not expose generic agent CRUD, credentials, services, receive/check/run, shell, script, URL fetch, publishing, scheduler or proxy tools. Deny unknown capabilities and changes of business identity. Later approved read-only wrappers must infer business from service identity, enforce existing membership, scope data and targets, and never accept model-provided authority.',
 '',
 'Logged-in Huginn owners are trusted by upstream SECURITY.md. Owner-scoped Agents APIs do not implement DFS business-scoped AI capabilities. Smokescreen/OUTBOUND_PROXY is a network layer, not a consent or approval gateway. Non-HTTP protocols require firewall restrictions. Internal alerts remain outside prospect emergency stops.',
 '',
 '| Agent source | Capability class | Future AI access |','|---|---|---|']
lines += ['| '+name+' | '+group+' | Deny until separately reviewed wrapper |' for name,group in rows]
(root/'docs/HUGINN_CAPABILITY_INVENTORY.md').write_text('\n'.join(lines)+'\n',encoding='utf-8')
tracked=subprocess.check_output(['git','ls-files','-z'],cwd=root).decode().split('\0')
patterns={
 'private-key':re.compile(rb'-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----'),
 'provider-key':re.compile(rb'sk-(?:proj-|ant-)?[A-Za-z0-9_-]{24,}'),
 'telegram-token':re.compile(rb'\b\d{8,12}:[A-Za-z0-9_-]{30,}\b'),
 'aws-key':re.compile(rb'\b(?:AKIA|ASIA)[A-Z0-9]{16}\b'),
 'github-token':re.compile(rb'\b(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{40,})\b'),
}
findings=[]
count=0
for relative in tracked:
    path=root/relative
    if not relative or not path.is_file(): continue
    data=path.read_bytes()
    count+=1
    for kind,pattern in patterns.items():
        for match in pattern.finditer(data):
            findings.append({'file':relative,'line':data[:match.start()].count(b'\n')+1,'pattern':kind})
summary={'scope':'current tracked tree only; custom pattern triage, not comprehensive Gitleaks/history scan','files':count,'matches':findings,'agents':len(rows),'categories':dict(collections.Counter(g for n,g in rows))}
(root/'.tmp/phase3f-source-triage.json').write_text(json.dumps(summary,indent=2))
print(json.dumps(summary))
