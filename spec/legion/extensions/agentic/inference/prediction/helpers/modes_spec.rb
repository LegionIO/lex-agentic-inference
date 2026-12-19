# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Legion::Extensions::Agentic::Inference::Prediction::Helpers::Modes do
  describe 'REASONING_MODES' do
    it 'is a frozen array of symbols' do
      expect(described_class::REASONING_MODES).to be_a(Array)
      expect(described_class::REASONING_MODES).to be_frozen
    end

    it 'contains exactly four modes' do
      expect(described_class::REASONING_MODES.size).to eq(4)
    end

    it 'includes fault_localization' do
      expect(described_class::REASONING_MODES).to include(:fault_localization)
    end

    it 'includes functional_mapping' do
      expect(described_class::REASONING_MODES).to include(:functional_mapping)
    end

    it 'includes boundary_testing' do
      expect(described_class::REASONING_MODES).to include(:boundary_testing)
    end

    it 'includes counterfactual' do
      expect(described_class::REASONING_MODES).to include(:counterfactual)
    end

    it 'contains only symbols' do
      expect(described_class::REASONING_MODES).to all(be_a(Symbol))
    end
  end

  describe 'configured prediction confidence' do
    subject(:minimum) { Legion::Extensions::Agentic::Inference::Helpers::ForecastSettings.prediction.fetch(:confidence_min) }

    it 'is 0.65' do
      expect(minimum).to eq(0.65)
    end

    it 'is a float' do
      expect(minimum).to be_a(Float)
    end

    it 'is in the valid 0.0-1.0 range' do
      expect(minimum).to be_between(0.0, 1.0)
    end
  end

  it 'configures the confidence of every supported mode' do
    defaults = Legion::Extensions::Agentic::Inference::Helpers::ForecastSettings.prediction
    expect(defaults[:mode_confidence].keys).to match_array(described_class::REASONING_MODES)
    expect(defaults[:mode_confidence]).to eq(fault_localization: 0.7, functional_mapping: 0.6, boundary_testing: 0.5, counterfactual: 0.4)
    expect(defaults).to include(context_weight: 0.02, max_context_bonus: 0.2)
  end

  describe 'configured prediction horizon' do
    subject(:horizon) { Legion::Extensions::Agentic::Inference::Helpers::ForecastSettings.prediction.fetch(:horizon_seconds) }

    it 'is 3600' do
      expect(horizon).to eq(3600)
    end

    it 'is an integer' do
      expect(horizon).to be_an(Integer)
    end

    it 'represents one hour in seconds' do
      expect(horizon).to eq(60 * 60)
    end
  end

  describe '.valid_mode?' do
    it 'returns true for fault_localization' do
      expect(described_class.valid_mode?(mode: :fault_localization)).to be true
    end

    it 'returns true for functional_mapping' do
      expect(described_class.valid_mode?(mode: :functional_mapping)).to be true
    end

    it 'returns true for boundary_testing' do
      expect(described_class.valid_mode?(mode: :boundary_testing)).to be true
    end

    it 'returns true for counterfactual' do
      expect(described_class.valid_mode?(mode: :counterfactual)).to be true
    end

    it 'returns false for an unknown mode symbol' do
      expect(described_class.valid_mode?(mode: :neural_network)).to be false
    end

    it 'returns false for a string form of a valid mode' do
      expect(described_class.valid_mode?(mode: 'fault_localization')).to be false
    end

    it 'returns false for nil' do
      expect(described_class.valid_mode?(mode: nil)).to be false
    end

    it 'returns false for an integer' do
      expect(described_class.valid_mode?(mode: 42)).to be false
    end

    it 'returns true for all REASONING_MODES members' do
      described_class::REASONING_MODES.each do |mode|
        expect(described_class.valid_mode?(mode: mode)).to be true
      end
    end
  end
end
