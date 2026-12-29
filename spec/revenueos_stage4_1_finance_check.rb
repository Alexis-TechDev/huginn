# frozen_string_literal: true

# Targeted verification suite for DFS RevenueOS R1 Stage 4.1:
# Financial Ledger immutability & scrubbing, F0-F5 autonomy, approval versioning,
# Reserve->Commit / Reserve->Release lifecycle, idempotency, and live PG concurrency.

db_cfg = ActiveRecord::Base.connection_db_config.configuration_hash
unless db_cfg[:host].to_s == 'dfs423-test-pg' && db_cfg[:database].to_s == 'dfs1b_checks'
  abort "REFUSING TO RUN outside disposable test database (got host=#{db_cfg[:host].inspect}, db=#{db_cfg[:database].inspect})"
end

require 'securerandom'

passed = 0
failed = 0

def run_check(label)
  ok = yield
  if ok
    puts "PASS: #{label}"
    1
  else
    puts "FAIL: #{label}"
    0
  end
rescue => e
  puts "FAIL: #{label} — #{e.class}: #{e.message}"
  0
end

def expect_error(error_class)
  yield
  false
rescue error_class
  true
end

def create_test_user!(tag)
  suffix = SecureRandom.hex(4)
  u = User.new(
    email: "s41_#{tag}_#{suffix}@example.test",
    username: "s41_#{tag}_#{suffix}",
    password: 'StrongTestPassword!2026',
    password_confirmation: 'StrongTestPassword!2026'
  )
  u.requires_no_invitation_code!
  u.confirmed_at = Time.current if u.respond_to?(:confirmed_at=)
  u.save!
  u
end

created_users = []
created_accounts = []

begin
  owner = create_test_user!('owner')
  created_users << owner

  acct = RevenueOS::CustomerAccount.create!(
    name: 'Finance Test Corp',
    slug: "fin-test-#{SecureRandom.hex(3)}",
    owner: owner,
    status: 'active'
  )
  created_accounts << acct
  RevenueOS::AccountMembership.create!(customer_account: acct, user: owner, role: 'owner', status: 'active')

  # 1. LedgerEntry immutability, secret/PAN/CVV scrubbing, sign checks, and idempotent post!
  r = run_check('LedgerEntry enforces immutability, scrubs PAN/CVV/PIN/OTP/secret metadata, and posts idempotently') do
    grant_key = "grant-#{SecureRandom.hex(4)}"
    e1 = RevenueOS::Finance::Ledger.post!(
      account: acct,
      entry_type: 'credit_grant',
      amount_minor: 100_000,
      idempotency_key: grant_key,
      metadata: {
        source: 'prepaid_pack',
        pan: '4111111111111111',
        card_number: '5500000000000004',
        cvv: '999',
        pin: '1234',
        otp: '654321',
        password: 'nope',
        token: 'tok_live',
        secret: 'sec_live',
        nested: { card_pan: '4111', ok: true }
      }
    )

    # Idempotent replay returns exact same entry
    e1_replay = RevenueOS::Finance::Ledger.post!(
      account: acct,
      entry_type: 'credit_grant',
      amount_minor: 100_000,
      idempotency_key: grant_key
    )

    # Conflicting replay raises IdempotencyConflictError
    conflict_blocked = expect_error(RevenueOS::Finance::Ledger::IdempotencyConflictError) do
      RevenueOS::Finance::Ledger.post!(
        account: acct,
        entry_type: 'credit_grant',
        amount_minor: 200_000,
        idempotency_key: grant_key
      )
    end

    # Immutability
    update_blocked = expect_error(ActiveRecord::ReadOnlyRecord) { e1.update!(amount_minor: 50_000) }
    destroy_blocked = expect_error(ActiveRecord::ReadOnlyRecord) { e1.destroy! }

    # Sign direction check (credit_debit cannot be positive)
    bad_sign_blocked = expect_error(ActiveRecord::RecordInvalid) do
      RevenueOS::Finance::Ledger.post!(
        account: acct,
        entry_type: 'credit_debit',
        amount_minor: 5_000,
        idempotency_key: "bad-sign-#{SecureRandom.hex(4)}"
      )
    end

    e1.reload
    scrubbed_ok = e1.metadata['source'] == 'prepaid_pack' &&
                  e1.metadata.dig('nested', 'ok') == true &&
                  %w[pan card_number cvv pin otp password token secret].none? { |k| e1.metadata.key?(k) } &&
                  !e1.metadata['nested'].key?('card_pan')

    bal = RevenueOS::Finance::Ledger.balance_minor(account: acct)

    e1.id == e1_replay.id && conflict_blocked && update_blocked && destroy_blocked &&
      bad_sign_blocked && scrubbed_ok && bal == 100_000
  end
  r == 1 ? passed += 1 : failed += 1

  # 2. F0/F1/F2/F3 autonomy enforcement, stale approval_version, paused budget, suspended account
  r = run_check('SpendingGuard enforces F0/F1/F2/F3 autonomy, default F2, stale approval_version, and fail-closed states') do
    budget = RevenueOS::Finance::BudgetAllocation.create!(
      customer_account: acct,
      name: 'Autonomy Test Budget',
      currency: 'NGN',
      limit_minor: 100_000
    )
    default_is_f2 = budget.financial_autonomy_level == 'F2'

    # F2 denied without explicit_human_approval
    f2_no_human = expect_error(RevenueOS::Finance::SpendingGuard::AuthorizationError) do
      RevenueOS::Finance::SpendingGuard.reserve!(
        budget: budget, amount_minor: 10_000, idempotency_key: "f2-no-#{SecureRandom.hex(4)}",
        expected_approval_version: 1, explicit_human_approval: false
      )
    end

    # F2 allowed with explicit_human_approval
    f2_res = RevenueOS::Finance::SpendingGuard.reserve!(
      budget: budget, amount_minor: 10_000, idempotency_key: "f2-yes-#{SecureRandom.hex(4)}",
      expected_approval_version: 1, explicit_human_approval: true
    )
    RevenueOS::Finance::SpendingGuard.release!(reservation: f2_res)

    # F0 & F1 always denied even with explicit_human_approval: true
    budget.update!(financial_autonomy_level: 'F0')
    f0_denied = expect_error(RevenueOS::Finance::SpendingGuard::AuthorizationError) do
      RevenueOS::Finance::SpendingGuard.reserve!(
        budget: budget, amount_minor: 10_000, idempotency_key: "f0-#{SecureRandom.hex(4)}",
        expected_approval_version: 1, explicit_human_approval: true
      )
    end

    budget.update!(financial_autonomy_level: 'F1')
    f1_denied = expect_error(RevenueOS::Finance::SpendingGuard::AuthorizationError) do
      RevenueOS::Finance::SpendingGuard.reserve!(
        budget: budget, amount_minor: 10_000, idempotency_key: "f1-#{SecureRandom.hex(4)}",
        expected_approval_version: 1, explicit_human_approval: true
      )
    end

    # F3 allowed without explicit_human_approval; stale approval_version rejected
    budget.update!(financial_autonomy_level: 'F3', approval_version: 2)
    stale_denied = expect_error(RevenueOS::Finance::SpendingGuard::StaleApprovalError) do
      RevenueOS::Finance::SpendingGuard.reserve!(
        budget: budget, amount_minor: 10_000, idempotency_key: "stale-#{SecureRandom.hex(4)}",
        expected_approval_version: 1
      )
    end

    f3_res = RevenueOS::Finance::SpendingGuard.reserve!(
      budget: budget, amount_minor: 10_000, idempotency_key: "f3-ok-#{SecureRandom.hex(4)}",
      expected_approval_version: 2
    )
    RevenueOS::Finance::SpendingGuard.release!(reservation: f3_res)

    # Paused budget denied
    budget.update!(status: 'paused')
    paused_denied = expect_error(RevenueOS::Finance::SpendingGuard::InvalidStateError) do
      RevenueOS::Finance::SpendingGuard.reserve!(
        budget: budget, amount_minor: 10_000, idempotency_key: "paused-#{SecureRandom.hex(4)}",
        expected_approval_version: 2
      )
    end
    budget.update!(status: 'active')

    # Suspended account denied
    acct.update!(status: 'suspended')
    susp_denied = expect_error(RevenueOS::Finance::SpendingGuard::AuthorizationError) do
      RevenueOS::Finance::SpendingGuard.reserve!(
        budget: budget, amount_minor: 10_000, idempotency_key: "susp-#{SecureRandom.hex(4)}",
        expected_approval_version: 2
      )
    end
    acct.update!(status: 'active')

    default_is_f2 && f2_no_human && f2_res.status == 'reserved' &&
      f0_denied && f1_denied && stale_denied && f3_res.status == 'reserved' &&
      paused_denied && susp_denied
  end
  r == 1 ? passed += 1 : failed += 1

  # 3. Reserve -> Commit & Reserve -> Release lifecycle + idempotent replay
  r = run_check('Reserve->Commit and Reserve->Release reconcile reserved/spent/available and Ledger balance idempotently') do
    budget = RevenueOS::Finance::BudgetAllocation.create!(
      customer_account: acct,
      name: 'Lifecycle Budget',
      currency: 'NGN',
      limit_minor: 100_000,
      financial_autonomy_level: 'F3'
    )

    res_key = "life-commit-#{SecureRandom.hex(4)}"
    res1 = RevenueOS::Finance::SpendingGuard.reserve!(
      budget: budget, amount_minor: 30_000, idempotency_key: res_key, expected_approval_version: 1
    )
    # Replay reserve! with same key does not double-reserve
    res1_replay = RevenueOS::Finance::SpendingGuard.reserve!(
      budget: budget, amount_minor: 30_000, idempotency_key: res_key, expected_approval_version: 1
    )
    budget.reload
    after_reserve_ok = (res1.id == res1_replay.id && budget.reserved_minor == 30_000 && budget.available_minor == 70_000)

    # Commit (and replay commit! — idempotent, single ledger debit)
    c1 = RevenueOS::Finance::SpendingGuard.commit!(reservation: res1)
    c1_replay = RevenueOS::Finance::SpendingGuard.commit!(reservation: res1)
    budget.reload
    bal_after_commit = RevenueOS::Finance::Ledger.balance_minor(account: acct)
    after_commit_ok = (c1.status == 'committed' && c1_replay.status == 'committed' &&
                       budget.reserved_minor == 0 && budget.spent_minor == 30_000 &&
                       budget.available_minor == 70_000 && bal_after_commit == 70_000)

    # Reserve -> Release restores available_minor with no ledger debit
    res2 = RevenueOS::Finance::SpendingGuard.reserve!(
      budget: budget, amount_minor: 20_000, idempotency_key: "life-rel-#{SecureRandom.hex(4)}", expected_approval_version: 1
    )
    rel2 = RevenueOS::Finance::SpendingGuard.release!(reservation: res2)
    budget.reload
    bal_after_release = RevenueOS::Finance::Ledger.balance_minor(account: acct)
    after_release_ok = (rel2.status == 'released' && budget.reserved_minor == 0 &&
                        budget.spent_minor == 30_000 && budget.available_minor == 70_000 &&
                        bal_after_release == 70_000)

    after_reserve_ok && after_commit_ok && after_release_ok
  end
  r == 1 ? passed += 1 : failed += 1

  # 4. Live PostgreSQL concurrency test: 4 parallel sessions competing for 60% of budget
  r = run_check('Concurrency: 4 parallel PG sessions reserving 60% simultaneously yield exactly 1 success, 0 deadlocks, no overspend') do
    budget = RevenueOS::Finance::BudgetAllocation.create!(
      customer_account: acct,
      name: 'Concurrency Budget',
      currency: 'NGN',
      limit_minor: 100_000,
      financial_autonomy_level: 'F3'
    )

    thread_count = 4
    ready_q = Queue.new
    go_q = Queue.new
    outcomes = Queue.new

    threads = thread_count.times.map do |i|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          ready_q << i
          go_q.pop
          begin
            res = RevenueOS::Finance::SpendingGuard.reserve!(
              budget: budget,
              amount_minor: 60_000,
              idempotency_key: "conc-#{i}-#{SecureRandom.hex(4)}",
              expected_approval_version: 1
            )
            outcomes << [:ok, res.id]
          rescue RevenueOS::Finance::SpendingGuard::InsufficientBudgetError
            outcomes << [:insufficient, nil]
          rescue => e
            outcomes << [:error, "#{e.class}: #{e.message}"]
          end
        end
      end
    end

    thread_count.times { ready_q.pop }
    thread_count.times { go_q << :go }
    threads.each(&:join)

    results = thread_count.times.map { outcomes.pop }
    ok_count = results.count { |tag, _| tag == :ok }
    insuff_count = results.count { |tag, _| tag == :insufficient }
    err_count = results.count { |tag, _| tag == :error }

    budget.reload
    ok_count == 1 &&
      insuff_count == (thread_count - 1) &&
      err_count == 0 &&
      budget.reserved_minor == 60_000 &&
      budget.spent_minor == 0 &&
      budget.available_minor == 40_000 &&
      (budget.reserved_minor + budget.spent_minor <= budget.limit_minor)
  end
  r == 1 ? passed += 1 : failed += 1

ensure
  acct_ids = created_accounts.map(&:id)
  RevenueOS::Finance::BudgetReservation.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Finance::BudgetAllocation.where(customer_account_id: acct_ids).delete_all
  RevenueOS::Finance::LedgerEntry.where(customer_account_id: acct_ids).delete_all
  created_accounts.uniq.each { |a| a.destroy if a&.persisted? }
  created_users.uniq.each { |u| u.destroy if u&.persisted? }
end

puts "SUMMARY: #{passed} passed, #{failed} failed"
raise "Stage 4.1 verification failed (#{failed} failed)" if failed > 0
