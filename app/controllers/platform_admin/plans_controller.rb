# frozen_string_literal: true

module PlatformAdmin
  class PlansController < BaseController
    before_action -> { require_platform_role!('super_admin', 'finance_admin', 'security_admin') }, only: [:index]
    before_action -> { require_platform_role!('super_admin', 'finance_admin') }, only: [:create, :create_version]

    def index
      plans = ::RevenueOS::SubscriptionPlan.includes(:plan_versions).order(created_at: :desc, id: :desc).limit(100)
      features = ::RevenueOS::Feature.order(:category, :key)

      render json: {
        plans: plans.map { |p| serialize_plan(p) },
        features: features.map { |f| serialize_feature(f) }
      }, status: 200
    end

    def create
      raw_code = (params[:code].presence || params[:slug].presence)
      raise ActionController::ParameterMissing, :code if raw_code.blank?

      plan = ::RevenueOS::SubscriptionPlan.create!(
        code: raw_code.to_s.strip.downcase,
        name: params.require(:name).to_s.strip,
        active: params.key?(:active) ? ActiveModel::Type::Boolean.new.cast(params[:active]) : true
      )

      ::RevenueOS::PlatformAdmin::AuditEntry.record!(
        event_type: 'platform_admin.plan.created',
        actor: current_user,
        target: plan,
        metadata: { plan_code: plan.code, name: plan.name, active: plan.active }
      )

      render json: { plan: serialize_plan(plan) }, status: 201
    end

    def create_version
      plan = ::RevenueOS::SubscriptionPlan.find(params[:id])
      version = nil

      ActiveRecord::Base.transaction do
        plan.lock!
        next_num = (plan.plan_versions.maximum(:version_number) || 0) + 1
        raw_features = Array(params[:feature_keys]).map { |k| k.to_s.strip }.reject(&:blank?).uniq

        version = plan.plan_versions.create!(
          version_number: next_num,
          currency: (params[:currency].presence || 'NGN').to_s.strip.upcase,
          monthly_price_minor: Integer(params.require(:monthly_price_minor)),
          annual_price_minor: parse_optional_int(params[:annual_price_minor]),
          business_limit: parse_optional_int(params[:business_limit]),
          human_limit: parse_optional_int(params[:human_limit]),
          ai_credits_monthly: parse_optional_int(params[:ai_credits_monthly]),
          discovery_monthly: parse_optional_int(params[:discovery_monthly]),
          storage_mb: parse_optional_int(params[:storage_mb]),
          feature_keys: raw_features,
          published: params.key?(:published) ? ActiveModel::Type::Boolean.new.cast(params[:published]) : true
        )

        ::RevenueOS::PlatformAdmin::AuditEntry.record!(
          event_type: 'platform_admin.plan_version.created',
          actor: current_user,
          target: version,
          metadata: {
            plan_code: plan.code,
            version_number: version.version_number,
            currency: version.currency,
            monthly_price_minor: version.monthly_price_minor,
            annual_price_minor: version.annual_price_minor,
            published: version.published
          }
        )
      end

      render json: { plan_version: serialize_version(version) }, status: 201
    end

    private

    def parse_optional_int(val)
      return nil if val.nil? || val.to_s.strip.empty?

      Integer(val)
    end

    def serialize_plan(plan)
      {
        id: plan.id,
        code: plan.code,
        name: plan.name,
        active: plan.active,
        created_at: plan.created_at&.iso8601,
        versions: plan.plan_versions.sort_by { |v| -v.version_number }.map { |v| serialize_version(v) }
      }
    end

    def serialize_version(v)
      {
        id: v.id,
        subscription_plan_id: v.subscription_plan_id,
        version_number: v.version_number,
        currency: v.currency,
        monthly_price_minor: v.monthly_price_minor,
        annual_price_minor: v.annual_price_minor,
        business_limit: v.business_limit,
        human_limit: v.human_limit,
        ai_credits_monthly: v.ai_credits_monthly,
        discovery_monthly: v.discovery_monthly,
        storage_mb: v.storage_mb,
        feature_keys: v.feature_keys,
        published: v.published,
        created_at: v.created_at&.iso8601
      }
    end

    def serialize_feature(f)
      {
        id: f.id,
        key: f.key,
        name: f.name,
        category: f.category,
        active: f.active
      }
    end
  end
end
