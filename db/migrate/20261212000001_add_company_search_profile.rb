class AddCompanySearchProfile < ActiveRecord::Migration[8.1]
  def change
    add_column :lead_intelligence_businesses, :services, :text, null: false, default: ''
    add_column :lead_intelligence_businesses, :search_keywords, :text, null: false, default: ''
  end
end
