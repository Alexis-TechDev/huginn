class CreateRevenueOSCacheEntries < ActiveRecord::Migration[8.1]
  def change
    create_table :revenue_os_cache_entries, id: false do |t|
      t.string :key, null: false, primary_key: true
      t.binary :value, null: false
      t.datetime :expires_at, null: true
      t.datetime :updated_at, null: false
    end

    add_index :revenue_os_cache_entries, :expires_at,
              where: 'expires_at IS NOT NULL',
              name: 'idx_ros_cache_entries_expires_at'
  end
end
