# frozen_string_literal: true

RSpec.describe Legion::Extensions::Agentic::Inference::ExpectationViolation::Runners::ExpectationViolation do
  let(:client) { Legion::Extensions::Agentic::Inference::ExpectationViolation::Helpers::Client.new }

  describe '#create_expectation' do
    it 'creates an expectation' do
      result = client.create_expectation(context: 'test', domain: :perf)
      expect(result[:success]).to be true
      expect(result[:expectation][:context]).to eq('test')
    end
  end

  describe '#evaluate_expectation' do
    it 'evaluates against expectation' do
      created = client.create_expectation(context: 'x', domain: :d)
      result = client.evaluate_expectation(expectation_id: created[:expectation][:id], actual_value: 0.9)
      expect(result[:success]).to be true
      expect(result[:violated]).to be true
    end
  end

  describe '#adapt_expectation_value' do
    it 'adapts the expected value' do
      created = client.create_expectation(context: 'x', domain: :d)
      result = client.adapt_expectation_value(expectation_id: created[:expectation][:id], actual_value: 0.8)
      expect(result[:success]).to be true
    end
  end

  describe '#recent_violations_report' do
    it 'returns recent violations' do
      result = client.recent_violations_report(limit: 5)
      expect(result[:success]).to be true
    end
  end

  describe '#violations_by_type_report' do
    it 'filters by type' do
      result = client.violations_by_type_report(type: :positive)
      expect(result[:success]).to be true
    end
  end

  describe '#most_violated_expectations' do
    it 'returns most violated' do
      result = client.most_violated_expectations(limit: 3)
      expect(result[:success]).to be true
    end
  end

  describe '#expectation_violation_stats' do
    it 'returns stats' do
      result = client.expectation_violation_stats
      expect(result[:success]).to be true
      expect(result).to include(:total_expectations, :total_violations)
    end
  end

  describe '#decay_violations' do
    let(:created_at) { Time.utc(2026, 1, 1) }

    before do
      allow(Time).to receive(:now).and_return(created_at)
      created = client.create_expectation(context: 'sample', domain: :test)
      client.evaluate_expectation(expectation_id: created[:expectation][:id], actual_value: 0.9)
    end

    it 'retains a violation at exactly one hour and prunes it after the boundary' do
      allow(Time).to receive(:now).and_return(created_at + 3600)
      expect(client.decay_violations).to eq(success: true, pruned: 0)
      allow(Time).to receive(:now).and_return(created_at + 3601)
      expect(client.decay_violations).to eq(success: true, pruned: 1)
    end

    it 'applies the current retention threshold independently of the timer and explicit arguments' do
      allow(Time).to receive(:now).and_return(created_at + 31)
      policy = { decay_interval_seconds: 900, threshold_seconds: 30 }
      Legion::Settings.with_overlay(extensions: { agentic: { inference: { expectation_violation: policy } } }) do
        expect(client.decay_violations(threshold_seconds: 60)).to eq(success: true, pruned: 0)
        expect(client.decay_violations).to eq(success: true, pruned: 1)
      end
      expect(Legion::Extensions::Agentic::Inference.settings[:expectation_violation][:threshold_seconds]).to eq(3600)
    end

    it 'uses the current retention threshold for a manual sweep even when the timer cannot start' do
      allow(Time).to receive(:now).and_return(created_at + 31)
      policy = { decay_interval_seconds: 0, threshold_seconds: 30 }
      Legion::Settings.with_overlay(extensions: { agentic: { inference: { expectation_violation: policy } } }) do
        expect(client.decay_violations(threshold_seconds: 60)).to eq(success: true, pruned: 0)
        expect(client.decay_violations).to eq(success: true, pruned: 1)
      end
    end

    it 'reports invalid configured thresholds without pruning' do
      allow(Time).to receive(:now).and_return(created_at + 3601)
      allow(client).to receive(:handle_exception)
      [nil, false, 0, -1, 0.25, '30', Float::INFINITY, Float::NAN].each do |value|
        policy = { threshold_seconds: value }
        Legion::Settings.with_overlay(extensions: { agentic: { inference: { expectation_violation: policy } } }) do
          expect(client.decay_violations).to include(success: false, error: /threshold_seconds/)
        end
      end
      expect(client).to have_received(:handle_exception).with(an_instance_of(ArgumentError), level: :warn, operation: :decay_violations).exactly(8).times
      expect(client.recent_violations_report[:count]).to eq(1)
    end

    it 'prunes stale violations with default threshold' do
      result = client.decay_violations
      expect(result[:success]).to be true
      expect(result[:pruned]).to be_a(Integer)
    end

    it 'accepts a custom threshold_seconds' do
      allow(Time).to receive(:now).and_return(created_at + 1)
      result = client.decay_violations(threshold_seconds: 0)
      expect(result).to eq(success: true, pruned: 1)
    end
  end
end
