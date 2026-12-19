# frozen_string_literal: true

require 'legion/extensions/agentic/inference/helpers/forecast_settings'

RSpec.describe Legion::Extensions::Agentic::Inference::Helpers::ForecastSettings do
  def configured(inference:, &)
    Legion::Settings.with_overlay({ extensions: { agentic: { inference: inference } } }, &)
  end

  it 'returns independent, frozen snapshots from the nested extension namespace' do
    defaults = Legion::Extensions::Agentic::Inference.default_settings
    expect(defaults[:forecast_evaluation]).to eq(max_episodes: 256, horizon_seconds: 3600)
    expect(described_class.limits).to eq(defaults[:forecast_evaluation])
    defaults[:forecast_evaluation][:max_episodes] = 1
    expect(described_class.limits).to eq(max_episodes: 256, horizon_seconds: 3600)
    expect(described_class.limits).to be_frozen
    expect(described_class.instance_variables).to be_empty
  end

  it 'combines fresh overrides with defaults while preserving the supplied settings and prior snapshots' do
    raw = { horizon_seconds: 7200 }.freeze
    first = configured(inference: { forecast_evaluation: raw }) { described_class.limits(request_id: 'test') }
    configured(inference: { forecast_evaluation: { max_episodes: 1 } }) do
      expect(described_class.limits(max_episodes: 9)).to eq(max_episodes: 1, horizon_seconds: 3600)
    end
    expect(first).to eq(max_episodes: 256, horizon_seconds: 7200)
    expect(raw).to eq(horizon_seconds: 7200)
    expect(described_class.limits).to eq(max_episodes: 256, horizon_seconds: 3600)
  end

  it 'rejects invalid extension or forecast sections before reading evidence' do
    configured(inference: false) { expect { described_class.limits }.to raise_error(ArgumentError, /agentic.inference/) }
    [nil, false, [], { max_episodes: 0 }, { max_episodes: -1 }, { max_episodes: '257' }, { max_episodes: 1.0 },
     { horizon_seconds: -1 }, { horizon_seconds: '60' }, { horizon_seconds: Float::INFINITY }].each do |policy|
      configured(inference: { forecast_evaluation: policy }) do
        expect { described_class.limits }.to raise_error(ArgumentError, /forecast_evaluation/)
      end
    end
  end

  it 'validates every prediction and hypothesis setting independently' do
    %i[prediction hypothesis_testing].each do |section|
      defaults = Legion::Extensions::Agentic::Inference.default_settings.fetch(section)
      defaults.each do |key, default|
        invalid = case default
                  when Hash then [nil, false, [], { unknown: 0.1 }, { default.keys.first => 1.1 }, { default.keys.first => Float::NAN }]
                  when Float then [false, -1, 1.1, Float::NAN, '0.5']
                  else [nil, '1', 0, 0.5]
                  end
        invalid.each do |value|
          configured(inference: { section => { key => value } }) do
            expect { described_class.public_send(section) }.to raise_error(ArgumentError, /#{section}\.#{key}/)
            expect(described_class.limits).to eq(max_episodes: 256, horizon_seconds: 3600)
          end
        end
      end
    end
  end

  it 'merges partial mode and trace overrides without changing or freezing the live configuration' do
    policy = { mode_confidence: { counterfactual: 0.2 }, outcome_valence: { partial: -1 } }
    configured(inference: { prediction: policy }) do
      values = described_class.prediction
      expect(values[:mode_confidence]).to eq(counterfactual: 0.2, fault_localization: 0.7, functional_mapping: 0.6, boundary_testing: 0.5)
      expect(values[:outcome_valence]).to eq(correct: 0.3, partial: -1, incorrect: -0.5)
      expect(values[:mode_confidence]).to be_frozen
      expect(policy[:mode_confidence]).to eq(counterfactual: 0.2)
      expect(policy[:mode_confidence]).not_to be_frozen
    end
    expect(described_class.prediction[:mode_confidence][:counterfactual]).to eq(0.4)
  end

  it 'checks the signed valence and nonnegative intensity ranges separately' do
    [{ outcome_valence: { incorrect: -1.1 } }, { outcome_intensity: { incorrect: -0.1 } },
     { mode_confidence: { functional_mapping: -0.2 } }].each do |policy|
      configured(inference: { prediction: policy }) do
        expect { described_class.prediction }.to raise_error(ArgumentError, /prediction/)
      end
    end
  end

  it 'rejects overlapping decision thresholds after merging defaults' do
    [{ disconfirmation_threshold: 0.8 }, { confirmation_threshold: 0.1 },
     { confirmation_threshold: 0.3, disconfirmation_threshold: 0.4 }].each do |policy|
      configured(inference: { hypothesis_testing: policy }) do
        expect { described_class.hypothesis_testing }.to raise_error(ArgumentError, /disconfirmation_threshold/)
      end
    end
  end
end
