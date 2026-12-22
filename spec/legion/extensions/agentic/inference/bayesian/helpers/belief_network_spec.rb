# frozen_string_literal: true

RSpec.describe Legion::Extensions::Agentic::Inference::Bayesian::Helpers::BeliefNetwork do
  let(:network) { described_class.new }

  def add(content: 'hypothesis', domain: :general, prior: nil, **)
    network.add_belief(content: content, domain: domain, prior: prior)
  end

  describe '#add_belief' do
    it 'adds a belief and returns it' do
      belief = add
      expect(belief).to be_a(Legion::Extensions::Agentic::Inference::Bayesian::Helpers::Belief)
      expect(network.count).to eq(1)
    end

    it 'uses provided prior' do
      belief = add(prior: 0.7)
      expect(belief.prior).to eq(0.7)
    end
  end

  describe '#update_belief' do
    it 'updates and returns the belief' do
      belief = add
      result = network.update_belief(belief_id: belief.id, evidence_id: 'ev-1', likelihood: 0.9)
      expect(result).to be_a(Legion::Extensions::Agentic::Inference::Bayesian::Helpers::Belief)
      expect(result.posterior).to be > 0.5
    end

    it 'returns nil for unknown belief_id' do
      result = network.update_belief(belief_id: 'nonexistent', evidence_id: 'ev-1', likelihood: 0.8)
      expect(result).to be_nil
    end
  end

  describe '#batch_update' do
    it 'normalizes against the current configured bounds' do
      high = add(content: 'high')
      low = add(content: 'low')
      Legion::Settings.with_overlay(extensions: { agentic: { inference: { bayesian: { prior_floor: 0.2, prior_ceiling: 0.7 } } } }) do
        posteriors = network.batch_update(evidence_id: 'pair', likelihoods: { high.id => 1, low.id => 0, 'unknown' => 0.4 })
        expect(high.posterior).to eq(0.7)
        expect(low.posterior).to be_within(0.0001).of(0.2 / 0.9)
        expect(posteriors).to eq(high.id => high.posterior, low.id => low.posterior)
      end
    end

    it 'updates multiple beliefs with same evidence' do
      b1 = add(content: 'h1', domain: :test)
      b2 = add(content: 'h2', domain: :test)
      likelihoods = { b1.id => 0.8, b2.id => 0.3 }

      result = network.batch_update(evidence_id: 'ev-batch', likelihoods: likelihoods)
      expect(result.size).to eq(2)
    end

    it 'returns empty hash for empty likelihoods' do
      result = network.batch_update(evidence_id: 'ev-1', likelihoods: {})
      expect(result).to be_empty
    end
  end

  describe '#most_probable' do
    it 'returns beliefs sorted by posterior descending' do
      add(content: 'low',  domain: :test, prior: 0.2)
      add(content: 'high', domain: :test, prior: 0.8)
      add(content: 'mid',  domain: :test, prior: 0.5)

      beliefs = network.most_probable
      expect(beliefs.first.posterior).to be >= beliefs.last.posterior
    end

    it 'limits results' do
      3.times { |idx| add(content: "h#{idx}", domain: :test) }
      expect(network.most_probable(limit: 2).size).to eq(2)
    end

    it 'filters by domain' do
      add(content: 'a', domain: :alpha)
      add(content: 'b', domain: :beta)
      results = network.most_probable(domain: :alpha)
      expect(results.all? { |b| b.domain == :alpha }).to be true
    end
  end

  describe '#least_probable' do
    it 'returns beliefs sorted by posterior ascending' do
      add(content: 'low',  domain: :test, prior: 0.1)
      add(content: 'high', domain: :test, prior: 0.9)

      beliefs = network.least_probable
      expect(beliefs.first.posterior).to be <= beliefs.last.posterior
    end
  end

  describe '#by_domain' do
    it 'returns only beliefs in specified domain' do
      add(content: 'a', domain: :alpha)
      add(content: 'b', domain: :beta)
      result = network.by_domain(domain: :alpha)
      expect(result.size).to eq(1)
      expect(result.first.domain).to eq(:alpha)
    end
  end

  describe '#posterior_distribution' do
    it 'returns normalized probabilities that sum to ~1' do
      add(content: 'h1', domain: :test, prior: 0.3)
      add(content: 'h2', domain: :test, prior: 0.7)

      dist = network.posterior_distribution(domain: :test)
      expect(dist.values.sum).to be_within(0.001).of(1.0)
    end

    it 'returns empty hash when no beliefs exist' do
      expect(network.posterior_distribution).to eq({})
    end
  end

  describe '#information_gain' do
    it 'compares the live bounded posterior with the stored prior without counting the projection as evidence' do
      item = add
      limits = { prior_ceiling: 0.75, likelihood_ceiling: 0.8 }
      Legion::Settings.with_overlay(extensions: { agentic: { inference: { bayesian: limits } } }) do
        expected = (0.75 * Math.log2(1.5)) + (0.25 * Math.log2(0.5))
        expect(network.information_gain(belief_id: item.id, likelihood: 1)).to be_within(1e-12).of(expected)
        expect(item.evidence_history).to be_empty
        expect(item.posterior).to eq(0.5)
        expect(network.update_belief(belief_id: item.id, likelihood: 1, evidence_id: 'actual').posterior).to eq(0.75)
      end
    end

    it 'keeps information gain finite when tiny priors are followed by stricter bounds' do
      item = Legion::Settings.with_overlay(extensions: { agentic: { inference: { bayesian: { prior_floor: 1e-320 } } } }) do
        add(prior: 0)
      end
      expect(item.prior).to eq(1e-320)
      expect(network.information_gain(belief_id: item.id, likelihood: 1)).to be_finite
    end

    it 'returns a non-negative float' do
      belief = add
      gain = network.information_gain(belief_id: belief.id, likelihood: 0.9)
      expect(gain).to be >= 0.0
      expect(network.information_gain(belief_id: belief.id, likelihood: 0.9, request_id: 'example')).to eq(gain)
    end

    it 'returns 0.0 for unknown belief' do
      gain = network.information_gain(belief_id: 'nonexistent', likelihood: 0.8)
      expect(gain).to eq(0.0)
    end

    it 'does not mutate the belief posterior' do
      belief = add
      before = belief.posterior
      network.information_gain(belief_id: belief.id, likelihood: 0.9)
      expect(belief.posterior).to eq(before)
    end

    it 'returns higher gain for more extreme likelihoods' do
      b1 = add(content: 'h1')
      b2 = add(content: 'h2')

      gain_strong = network.information_gain(belief_id: b1.id, likelihood: 0.95)
      gain_weak   = network.information_gain(belief_id: b2.id, likelihood: 0.55)
      expect(gain_strong).to be > gain_weak
    end
  end

  describe '#entropy' do
    it 'returns 0.0 when no beliefs' do
      expect(network.entropy).to eq(0.0)
    end

    it 'returns a positive float when beliefs exist' do
      2.times { |idx| add(content: "h#{idx}") }
      expect(network.entropy).to be > 0.0
    end
  end

  describe '#decay_all' do
    it 'applies a new decay rate to existing evidence and respects an explicit zero rate' do
      item = add
      item.update(likelihood: 0.9, evidence_id: 'initial')
      updated = item.last_updated_at
      Legion::Settings.with_overlay(extensions: { agentic: { inference: { bayesian: { decay_rate: 0 } } } }) do
        expect(network.decay_all).to eq(0)
        expect(item.posterior).to eq(0.9)
        expect(item.last_updated_at).to equal(updated)
      end
      Legion::Settings.with_overlay(extensions: { agentic: { inference: { bayesian: { decay_rate: 0.5 } } } }) do
        expect(network.decay_all).to eq(1)
        expect(item.posterior).to be_within(1e-12).of(0.7)
      end
      network.decay_all
      expect(item.posterior).to be_within(1e-12).of(0.698)
    end

    it 'returns count of beliefs updated' do
      3.times { |idx| add(content: "h#{idx}") }
      expect(network.decay_all).to eq(3)
    end

    it 'drifts posterior toward prior' do
      belief = add(prior: 0.5)
      belief.update(likelihood: 0.9, evidence_id: 'ev-1')
      before = belief.posterior

      network.decay_all

      after = belief.posterior
      expect(after).to be < before
    end
  end

  describe '#to_h' do
    it 'includes belief_count and beliefs keys' do
      add
      hash = network.to_h
      expect(hash).to have_key(:belief_count)
      expect(hash).to have_key(:beliefs)
      expect(hash[:belief_count]).to eq(1)
    end
  end
end
