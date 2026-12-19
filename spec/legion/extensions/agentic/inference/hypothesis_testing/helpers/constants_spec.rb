# frozen_string_literal: true

require 'legion/extensions/agentic/inference/hypothesis_testing/helpers/constants'

RSpec.describe Legion::Extensions::Agentic::Inference::HypothesisTesting::Helpers::Constants do
  it 'configures capacity for 300 hypotheses by default' do
    expect(Legion::Extensions::Agentic::Inference::Helpers::ForecastSettings.hypothesis_testing[:max_hypotheses]).to eq(300)
  end

  it 'preserves the default hypothesis scoring policy' do
    expect(Legion::Extensions::Agentic::Inference::Helpers::ForecastSettings.hypothesis_testing).to include(
      confirmation_threshold: 0.8, disconfirmation_threshold: 0.2, evidence_weight: 0.1, prior_default: 0.5
    )
  end

  it 'defines all five STATUS_LABELS keys' do
    expect(described_class::STATUS_LABELS.keys).to match_array(%i[proposed testing confirmed disconfirmed inconclusive])
  end

  it 'defines five CONFIDENCE_LABELS entries' do
    expect(described_class::CONFIDENCE_LABELS.size).to eq(5)
  end

  it 'includes certain, confident, leaning, uncertain, agnostic labels' do
    labels = described_class::CONFIDENCE_LABELS.map { |_, label| label }
    expect(labels).to match_array(%w[certain confident leaning uncertain agnostic])
  end
end
