# frozen_string_literal: true

RSpec.describe Legion::Extensions::Agentic::Inference::Bayesian::Helpers::Belief do
  let(:belief) { described_class.new(content: 'test hypothesis', domain: :general) }

  describe '#initialize' do
    it 'sets prior and posterior to default' do
      expect(belief.prior).to eq(0.5)
      expect(belief.posterior).to eq(belief.prior)
    end

    it 'generates a uuid id' do
      expect(belief.id).to match(/\A[0-9a-f-]{36}\z/)
    end

    it 'starts with empty evidence_history' do
      expect(belief.evidence_history).to be_empty
    end

    it 'clamps prior to floor/ceiling' do
      high = described_class.new(content: 'test', domain: :x, prior: 1.5)
      low  = described_class.new(content: 'test', domain: :x, prior: -0.1)
      expect(high.prior).to eq(0.999)
      expect(low.prior).to eq(0.001)
    end

    it 'applies both live bounds to new priors without changing an existing prior' do
      original = belief
      overrides = { prior_default: 0.0, prior_floor: 0.15, prior_ceiling: 0.7 }
      Legion::Settings.with_overlay(extensions: { agentic: { inference: { bayesian: overrides } } }) do
        expect(described_class.new(content: 'low', domain: :test).prior).to eq(0.15)
        expect(described_class.new(content: 'high', domain: :test, prior: 1.0).prior).to eq(0.7)
        expect(described_class.new(content: 'explicit', domain: :test, prior: 0.25).prior).to eq(0.25)
        expect(original.prior).to eq(0.5)
      end
      expect(described_class.new(content: 'current', domain: :test).prior).to eq(0.5)
    end

    it 'rejects explicit invalid priors instead of substituting the configured prior' do
      [false, '0.5', Float::INFINITY, Float::NAN].each do |prior|
        expect { described_class.new(content: 'invalid', domain: :test, prior: prior) }.to raise_error(ArgumentError, /prior/)
      end
    end
  end

  describe '#update' do
    it 'raises posterior when likelihood is high' do
      before = belief.posterior
      belief.update(likelihood: 0.9, evidence_id: 'ev-1')
      expect(belief.posterior).to be > before
    end

    it 'lowers posterior when likelihood is low' do
      before = belief.posterior
      belief.update(likelihood: 0.1, evidence_id: 'ev-1')
      expect(belief.posterior).to be < before
    end

    it 'records evidence in history' do
      belief.update(likelihood: 0.8, evidence_id: 'ev-1')
      expect(belief.evidence_history.size).to eq(1)
      expect(belief.evidence_history.first[:evidence_id]).to eq('ev-1')
    end

    it 'increments update_count' do
      belief.update(likelihood: 0.7, evidence_id: 'ev-1')
      belief.update(likelihood: 0.6, evidence_id: 'ev-2')
      expect(belief.update_count).to eq(2)
    end

    it 'clamps posterior within bounds' do
      10.times { |idx| belief.update(likelihood: 0.999, evidence_id: "ev-#{idx}") }
      expect(belief.posterior).to be_between(0.001, 0.999)
    end

    it 'limits stored evidence on the next write while retaining the original count' do
      3.times { |idx| belief.update(likelihood: 0.5, evidence_id: "ev-#{idx}") }
      Legion::Settings.with_overlay(extensions: { agentic: { inference: { bayesian: { max_history: 1 } } } }) do
        belief.update(likelihood: 0.5, evidence_id: 'latest')
        expect(belief.evidence_history.map { |row| row[:evidence_id] }).to eq(['latest'])
        expect(belief.update_count).to eq(4)
      end
      belief.update(likelihood: 0.5, evidence_id: 'after')
      expect(belief.evidence_history.map { |row| row[:evidence_id] }).to eq(%w[latest after])
    end

    it 'keeps odds finite at either configured probability margin' do
      limits = { prior_floor: 0.05, prior_ceiling: 0.8, likelihood_floor: 0.1, likelihood_ceiling: 0.9 }
      Legion::Settings.with_overlay(extensions: { agentic: { inference: { bayesian: limits } } }) do
        4.times { |index| belief.update(likelihood: 0, evidence_id: "low-#{index}") }
        expect(belief.posterior).to eq(0.05)
        expect(belief.log_odds).to be_finite
        expect(belief.evidence_history.last[:likelihood]).to eq(0.1)
        4.times { |index| belief.update(likelihood: 1, evidence_id: "high-#{index}") }
        expect(belief.posterior).to eq(0.8)
        expect(belief.log_odds).to be_finite
        expect(belief.evidence_history.last[:likelihood]).to eq(0.9)
      end
    end
  end

  describe '#log_odds' do
    it 'returns 0.0 at prior 0.5' do
      expect(belief.log_odds).to be_within(0.001).of(0.0)
    end

    it 'returns positive value when posterior > 0.5' do
      belief.update(likelihood: 0.9, evidence_id: 'ev-1')
      expect(belief.log_odds).to be > 0.0
    end

    it 'returns negative value when posterior < 0.5' do
      belief.update(likelihood: 0.1, evidence_id: 'ev-1')
      expect(belief.log_odds).to be < 0.0
    end
  end

  describe '#confidence_label' do
    it 'returns :leaning for default prior 0.5' do
      expect(belief.confidence_label).to eq(:leaning)
    end

    it 'returns :certain for high posterior' do
      high = described_class.new(content: 'test', domain: :x, prior: 0.95)
      expect(high.confidence_label).to eq(:certain)
    end

    it 'returns :doubtful for low posterior' do
      low = described_class.new(content: 'test', domain: :x, prior: 0.1)
      expect(low.confidence_label).to eq(:doubtful)
    end

    it 'returns :confident for posterior in 0.7..0.9' do
      conf = described_class.new(content: 'test', domain: :x, prior: 0.8)
      expect(conf.confidence_label).to eq(:confident)
    end

    it 'returns :uncertain for posterior in 0.3..0.5' do
      unc = described_class.new(content: 'test', domain: :x, prior: 0.4)
      expect(unc.confidence_label).to eq(:uncertain)
    end
  end

  describe '#surprise' do
    it 'uses the configured lower bound while retaining zero surprise for certainty' do
      limits = { likelihood_floor: 0.25, likelihood_ceiling: 0.75 }
      Legion::Settings.with_overlay(extensions: { agentic: { inference: { bayesian: limits } } }) do
        expect(belief.surprise(observation_likelihood: 0)).to eq(2.0)
        expect(belief.surprise(observation_likelihood: 1)).to eq(0.0)
      end
    end

    it 'returns 0.0 for certain observation (likelihood 1.0)' do
      expect(belief.surprise(observation_likelihood: 1.0)).to be_within(0.001).of(0.0)
    end

    it 'returns positive surprise for unlikely observation' do
      expect(belief.surprise(observation_likelihood: 0.125)).to be_within(0.001).of(3.0)
    end
  end

  describe '#stale?' do
    it 'uses the current age threshold and honors explicit deadlines' do
      now = belief.last_updated_at
      allow(Time).to receive(:now).and_return(now + 11)
      expect(belief).not_to be_stale
      Legion::Settings.with_overlay(extensions: { agentic: { inference: { bayesian: { stale_seconds: 10 } } } }) do
        expect(belief).to be_stale
        expect(belief.stale?(threshold: 11)).to be(false)
      end
      expect(belief).not_to be_stale
    end
  end

  describe '#reset_to_prior!' do
    it 'resets posterior to original prior' do
      belief.update(likelihood: 0.9, evidence_id: 'ev-1')
      expect(belief.posterior).not_to eq(belief.prior)
      belief.reset_to_prior!
      expect(belief.posterior).to eq(belief.prior)
    end

    it 'clears evidence history and update count' do
      belief.update(likelihood: 0.8, evidence_id: 'ev-1')
      belief.reset_to_prior!
      expect(belief.evidence_history).to be_empty
      expect(belief.update_count).to eq(0)
    end
  end

  describe '#to_h' do
    it 'includes all required keys' do
      hash = belief.to_h
      %i[id content domain prior posterior confidence_label log_odds update_count
         evidence_history created_at last_updated_at].each do |key|
        expect(hash).to have_key(key)
      end
    end
  end
end
