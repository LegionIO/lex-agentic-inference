# frozen_string_literal: true

require 'open3'
require 'tmpdir'
require 'legion/extensions/agentic/inference/settings'

RSpec.describe Legion::Extensions::Agentic::Inference, 'settings' do
  let(:bayesian) { Legion::Extensions::Agentic::Inference::Bayesian::Client.new }
  let(:predictor) { Legion::Extensions::Agentic::Inference::Prediction::Client.new }
  let(:tester) { Legion::Extensions::Agentic::Inference::HypothesisTesting::Client.new }

  def configured(inference:, &)
    Legion::Settings.with_overlay({ extensions: { agentic: { inference: inference } } }, &)
  end

  it 'uses the native extension helper and keeps per-call defaults separate from the live settings' do
    defaults = described_class.default_settings
    expect(described_class.method(:settings).owner).to eq(Legion::Settings::Helper)
    expect(defaults[:forecast_evaluation]).to eq(max_episodes: 256, horizon_seconds: 3600)
    # Nested clients can already own a :client entry alongside a timer interval.
    defaults.each do |section, values|
      expect(described_class.settings.fetch(section)).to include(values)
    end
    defaults[:forecast_evaluation][:max_episodes] = 1
    expect(described_class.settings[:forecast_evaluation]).to eq(max_episodes: 256, horizon_seconds: 3600)
    expect(described_class.default_settings[:forecast_evaluation]).to eq(max_episodes: 256, horizon_seconds: 3600)
  end

  it 'loads partial settings before discovery and replays defaults on a real reload without replacing sibling extensions' do
    script = <<~RUBY
      require 'legion/settings'
      path = ARGV.fetch(0)
      Legion::Settings.load(config_file: path)
      Legion::Settings.get.load_module_settings(extensions: { agentic: { sibling: { enabled: true } } })
      require 'legion/extensions/agentic/inference/bayesian/client'
      bayesian = Legion::Extensions::Agentic::Inference::Bayesian::Client.new
      raise 'lost Bayesian prior' unless bayesian.add_bayesian_belief(content: 'first', domain: :test)[:prior] == 0.6
      require 'legion/extensions/agentic/inference/forecast_evaluation'
      require 'legion/extensions/agentic/inference/prediction/client'
      require 'legion/extensions/agentic/inference/hypothesis_testing/client'

      predictor = Legion::Extensions::Agentic::Inference::Prediction::Client.new
      tester = Legion::Extensions::Agentic::Inference::HypothesisTesting::Client.new
      raise 'lost sibling' unless Legion::Settings[:extensions][:agentic][:sibling][:enabled] == false
      raise 'lost override' unless predictor.predict(mode: :boundary_testing)[:confidence] == 0.0
      raise 'lost default' unless predictor.predict(mode: :functional_mapping)[:confidence] == 0.6
      raise 'wrong prior' unless tester.propose_hypothesis(description: 'first')[:prior] == 0.5
      raise 'wrong horizon' unless Legion::Extensions::Agentic::Inference.settings[:forecast_evaluation][:horizon_seconds] == 10
      raise 'lost timer override' unless Legion::Extensions::Agentic::Inference.settings[:coherence][:update_interval_seconds] == 17
      File.write(path, Legion::JSON.dump({ extensions: { agentic: { inference: { hypothesis_testing: { prior_default: 0.25 } } } } }))
      Legion::Settings.reload!
      raise 'stale Bayesian prior' unless bayesian.add_bayesian_belief(content: 'second', domain: :test)[:prior] == 0.5
      raise 'changed original prior' unless bayesian.most_probable_beliefs[:beliefs].first[:prior] == 0.6
      raise 'lost sibling defaults' unless Legion::Settings[:extensions][:agentic][:sibling][:enabled] == true
      raise 'stale prediction' unless predictor.predict(mode: :boundary_testing)[:confidence] == 0.5
      raise 'stale prior' unless tester.propose_hypothesis(description: 'second')[:prior] == 0.25
      raise 'stale horizon' unless Legion::Extensions::Agentic::Inference.settings[:forecast_evaluation][:horizon_seconds] == 3600
      raise 'stale timer' unless Legion::Extensions::Agentic::Inference.settings[:coherence][:update_interval_seconds] == 120
    RUBY
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'config.json')
      overrides = { forecast_evaluation: { horizon_seconds: 10 }, prediction: { mode_confidence: { boundary_testing: 0.0 } }, bayesian: { prior_default: 0.6 } }
      overrides[:coherence] = { update_interval_seconds: 17 }
      File.write(path, Legion::JSON.dump({ extensions: { agentic: { sibling: { enabled: false }, inference: overrides } } }))
      env = { 'HOME' => dir, 'LEGION_DNS_BOOTSTRAP' => 'false' }
      _, error, status = Open3.capture3(env, RbConfig.ruby, '-Ilib', '-e', script, path)
      expect(status).to be_success, error
    end
  end

  it 'combines fresh overrides with defaults while preserving the supplied settings and prior snapshots' do
    raw = { horizon_seconds: 7200 }.freeze
    first = configured(inference: { forecast_evaluation: raw }) { described_class.settings[:forecast_evaluation] }
    configured(inference: { forecast_evaluation: { max_episodes: 1 } }) do
      expect(described_class.settings[:forecast_evaluation]).to eq(max_episodes: 1, horizon_seconds: 3600)
      expect(described_class.evaluate_forecasts(episodes: [], task: 'review', request_id: 'test')).to include(samples: 0)
    end
    expect(first).to eq(max_episodes: 256, horizon_seconds: 7200)
    expect(raw).to eq(horizon_seconds: 7200)
    expect(described_class.settings[:forecast_evaluation]).to eq(max_episodes: 256, horizon_seconds: 3600)
  end

  it 'uses the extension namespace for nested runners even when the host has its own settings' do
    predictor_host = Object.new.extend(Legion::Extensions::Agentic::Inference::Prediction::Runners::Prediction)
    tester_host = Object.new.extend(Legion::Extensions::Agentic::Inference::HypothesisTesting::Runners::HypothesisTesting)
    [predictor_host, tester_host].each { |host| host.define_singleton_method(:settings) { raise 'host settings are unrelated' } }
    configured(inference: { prediction: { confidence_min: 0.0 }, hypothesis_testing: { prior_default: 0.0 } }) do
      expect(predictor_host.predict(mode: :counterfactual, confidence: 0)).to include(actionable: true)
      expect(tester_host.propose_hypothesis(description: 'example')).to include(prior: 0.0)
    end
  end

  it 'rejects invalid extension or forecast sections before reading evidence' do
    evaluate = -> { described_class.evaluate_forecasts(episodes: [], task: 'review') }
    configured(inference: false) { expect(&evaluate).to raise_error(ArgumentError, /agentic.inference/) }
    [nil, false, [], { max_episodes: 0 }, { max_episodes: -1 }, { max_episodes: '257' }, { max_episodes: 1.0 },
     { horizon_seconds: -1 }, { horizon_seconds: '60' }, { horizon_seconds: Float::INFINITY }].each do |policy|
      configured(inference: { forecast_evaluation: policy }) do
        expect(&evaluate).to raise_error(ArgumentError, /forecast_evaluation/)
      end
    end
  end

  it 'validates every Bayesian, prediction and hypothesis setting independently' do
    operations = {
      bayesian:           -> { bayesian.add_bayesian_belief(content: 'example', domain: :test) },
      prediction:         -> { predictor.predict(mode: :counterfactual) },
      hypothesis_testing: -> { tester.propose_hypothesis(description: 'example') }
    }
    operations.each do |section, operation|
      defaults = described_class.default_settings[section]
      defaults.each do |key, default|
        invalid = case default
                  when Hash then [nil, false, [], { unknown: 0.1 }, { nil => 0.1 }, { default.keys.first => 1.1 }, { default.keys.first => Float::NAN }]
                  when Float then [false, -1, 1.1, Float::NAN, '0.5']
                  when String then [nil, false, 1, '', ' ']
                  else [nil, '1', 0, 0.5]
                  end
        invalid.each do |value|
          configured(inference: { section => { key => value } }) do
            expect(&operation).to raise_error(ArgumentError, /#{section}\.#{key}/)
            expect(described_class.settings[:forecast_evaluation]).to eq(max_episodes: 256, horizon_seconds: 3600)
            expect(described_class.evaluate_forecasts(episodes: [], task: 'review')).to include(samples: 0)
          end
        end
      end
    end
    expect(predictor.pending_predictions[:count]).to eq(0)
    expect(tester.hypothesis_report[:total]).to eq(0)
    expect(bayesian.bayesian_belief_stats[:total_beliefs]).to eq(0)
  end

  it 'rejects zero, unity and reversed probability bounds before applying evidence' do
    id = bayesian.add_bayesian_belief(content: 'example', domain: :test)[:belief_id]
    %i[prior likelihood].each do |kind|
      floor = :"#{kind}_floor"
      ceiling = :"#{kind}_ceiling"
      [{ floor => 0 }, { ceiling => 1 }, { floor => 0.6, ceiling => 0.6 }, { floor => 0.7, ceiling => 0.6 }].each do |bounds|
        configured(inference: { bayesian: bounds }) do
          expect { bayesian.update_bayesian_belief(belief_id: id, likelihood: 0.75, evidence_id: 'invalid') }.to raise_error(ArgumentError, /#{kind}_floor/)
        end
      end
    end
    expect(bayesian.most_probable_beliefs[:beliefs]).to contain_exactly(include(update_count: 0, posterior: 0.5))
  end

  it 'rejects malformed shared label thresholds before either engine retains a record' do
    [nil, false, { certain: 0.7 }, { confident: 0.4 }, { leaning: Float::NAN }, { uncertain: -0.1 }, { unknown: 0.2 }].each do |thresholds|
      configured(inference: { confidence_thresholds: thresholds }) do
        expect { tester.propose_hypothesis(description: 'test') }.to raise_error(ArgumentError, /confidence_thresholds/)
        expect { bayesian.add_bayesian_belief(content: 'test', domain: :test) }.to raise_error(ArgumentError, /confidence_thresholds/)
      end
    end
    expect(tester.hypothesis_report[:total]).to eq(0)
    expect(bayesian.bayesian_belief_stats[:total_beliefs]).to eq(0)
  end

  it 'uses the configured label boundaries without changing evidence, posterior or verdict' do
    bayesian.add_bayesian_belief(content: 'example', domain: :test, prior: 0.75)
    id = tester.propose_hypothesis(description: 'example', prior: 0.75)[:hypothesis_id]
    configured(inference: { confidence_thresholds: { certain: 0.75 } }) do
      expect(bayesian.most_probable_beliefs[:beliefs]).to contain_exactly(include(confidence_label: :certain, posterior: 0.75, update_count: 0))
      expect(tester.evaluate_hypothesis(hypothesis_id: id)).to include(confidence_label: 'certain', status: :proposed, evidence_count: 0)
    end
    expect(bayesian.most_probable_beliefs[:beliefs]).to contain_exactly(include(confidence_label: :confident, posterior: 0.75, update_count: 0))
    expect(tester.evaluate_hypothesis(hypothesis_id: id)).to include(confidence_label: 'confident', status: :proposed, evidence_count: 0)
  end

  it 'keeps concurrent Bayesian and hypothesis overrides local to each thread' do
    workers = [0.65, 0.35].map do |prior|
      Thread.new do
        configured(inference: { bayesian: { prior_default: prior }, hypothesis_testing: { prior_default: prior } }) do
          b = Legion::Extensions::Agentic::Inference::Bayesian::Helpers::Belief.new(content: 'test', domain: :test)
          h = Legion::Extensions::Agentic::Inference::HypothesisTesting::Helpers::Hypothesis.new(description: 'test')
          [b.prior, h.prior]
        end
      end
    end
    expect(workers.map(&:value)).to eq([[0.65, 0.65], [0.35, 0.35]])
    expect(described_class.settings[:bayesian][:prior_default]).to eq(0.5)
    expect(described_class.settings[:hypothesis_testing][:prior_default]).to eq(0.5)
  end

  it 'uses the current default domain only when creating a new hypothesis without an explicit domain' do
    configured(inference: { hypothesis_testing: { default_domain: 'review' } }) do
      expect(tester.propose_hypothesis(description: 'inferred')[:domain]).to eq('review')
      expect(tester.propose_hypothesis(description: 'explicit', domain: 'release')[:domain]).to eq('release')
      expect(Legion::Extensions::Agentic::Inference::HypothesisTesting::Helpers::Hypothesis.new(description: 'standalone').domain).to eq('review')
    end
    expect(tester.propose_hypothesis(description: 'new')[:domain]).to eq('general')
    expect(tester.competing_hypotheses(domain: 'review')[:hypotheses]).to contain_exactly(include(description: 'inferred'))
  end

  it 'merges partial mode and trace overrides without changing or freezing the live configuration' do
    policy = { mode_confidence: { counterfactual: 0.2 }, outcome_valence: { partial: -1 } }
    configured(inference: { prediction: policy }) do
      values = described_class.settings[:prediction]
      expect(values[:mode_confidence]).to eq(counterfactual: 0.2, fault_localization: 0.7, functional_mapping: 0.6, boundary_testing: 0.5)
      expect(values[:outcome_valence]).to eq(correct: 0.3, partial: -1, incorrect: -0.5)
      expect(predictor.predict(mode: :counterfactual)).to include(confidence: 0.2)
      expect(values[:mode_confidence]).not_to equal(policy[:mode_confidence])
      expect(policy[:mode_confidence]).to eq(counterfactual: 0.2)
      expect(policy[:mode_confidence]).not_to be_frozen
    end
    expect(described_class.settings[:prediction][:mode_confidence][:counterfactual]).to eq(0.4)
  end

  it 'checks the signed valence and nonnegative intensity ranges separately' do
    [{ outcome_valence: { incorrect: -1.1 } }, { outcome_intensity: { incorrect: -0.1 } },
     { mode_confidence: { functional_mapping: -0.2 } }].each do |policy|
      configured(inference: { prediction: policy }) do
        expect { predictor.predict(mode: :counterfactual) }.to raise_error(ArgumentError, /prediction/)
      end
    end
  end

  it 'rejects overlapping decision thresholds after merging defaults' do
    [{ disconfirmation_threshold: 0.8 }, { confirmation_threshold: 0.1 },
     { confirmation_threshold: 0.3, disconfirmation_threshold: 0.4 }].each do |policy|
      configured(inference: { hypothesis_testing: policy }) do
        expect { tester.propose_hypothesis(description: 'example') }.to raise_error(ArgumentError, /disconfirmation_threshold/)
      end
    end
  end
end
