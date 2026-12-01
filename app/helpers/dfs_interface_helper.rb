module DfsInterfaceHelper
  DFS_NAME = 'DFS Lead Intelligence System'
  DFS_SHORT_NAME = 'DFS Lead Intelligence'
  DFS_TAGLINE = 'Forge Skills. Build Solutions.'
  SECTIONS = {
    'Overview' => ['Overview', '◫'], 'Pipeline' => ['Lead Management', '▤'],
    'Workflows' => ['Workflows', '◇'], 'Discovery' => ['Live Discovery', '◎'],
    'Intelligence' => ['AI Intelligence', '✧'], 'Approvals' => ['Approvals', '✓'],
    'Followups' => ['Follow-ups', '◷'], 'Notifications' => ['Notifications', '◌'],
    'Analytics' => ['Analytics', '▥'], 'Settings' => ['Settings', '⚙']
  }.freeze

  def dfs_title(section)
    SECTIONS.fetch(section, ['Lead details']).first
  end

  def dfs_logo(size: 32)
    image_tag('/dfs-brand/icon-192.png', alt: 'DFS DevForge', width: size, height: size, class: 'dfs-logo')
  end
end
