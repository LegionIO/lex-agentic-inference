# frozen_string_literal: true

require 'legion/extensions/agentic/inference/hypothesis_testing/client'

RSpec.describe Legion::Extensions::Agentic::Inference::HypothesisTesting::Runners::HypothesisTesting do
  let(:client) { Legion::Extensions::Agentic::Inference::HypothesisTesting::Client.new }

  it 'exposes the runner operations without making its private registry accessible' do
    expect(described_class).to respond_to(:propose_hypothesis, :hypothesis, :test_hypothesis)
    expect(client).not_to respond_to(:hypothesis_engine, :hypothesis_key)
  end

  it 'keeps the stored ID, description, domain and timestamp separate from inputs and runner results' do
    description = +'first'
    domain = +'review'
    proposal = client.propose_hypothesis(description: description, domain: domain)
    id = proposal.fetch(:hypothesis_id).dup
    description.replace('other')
    domain.replace('elsewhere')
    proposal[:hypothesis_id].replace('external')
    proposal[:description].replace('updated')
    proposal[:domain].replace('private')

    original = client.hypothesis(hypothesis_id: id).fetch(:hypothesis)
    expect(original).to include(id: id, description: 'first', domain: 'review')
    rows = [original, client.most_confident_hypotheses[:hypotheses].first,
            client.competing_hypotheses(domain: 'review')[:hypotheses].first, client.hypothesis_report[:most_confident].first]
    rows.each do |row|
      row[:description].replace('altered')
      row[:domain].replace('modified')
      row[:id].replace('alias')
      row[:created_at].localtime('+03:00')
    end
    fresh = client.get_hypothesis(hypothesis_id: id).fetch(:hypothesis)
    expect(fresh).to include(id: id, description: 'first', domain: 'review')
    expect(fresh[:created_at]).to be_utc
    expect(client.hypothesis(hypothesis_id: 'alias')).to eq(found: false)
  end

  it 'returns a single consistent evidence count per accepted concurrent receipt' do
    scope = { agent_id: 'agent', identity: 'reader' }
    id = client.propose_hypothesis(description: 'test', **scope).fetch(:hypothesis_id)
    results = Array.new(12) do |index|
      Thread.new do
        client.test_hypothesis(hypothesis_id: id, evidence_id: "receipt-#{index}", evidence_strength: 0.01, **scope)
      end
    end.map(&:value)
    expect(results.map { |result| result[:evidence_count] }).to match_array((1..12).to_a)
    results.first[:hypothesis_id].replace('changed')
    client.evaluate_hypothesis(hypothesis_id: id, **scope)[:hypothesis_id].replace('changed')
    expect(client.hypothesis(hypothesis_id: id, **scope).fetch(:hypothesis)).to include(id: id, evidence_count: 12)
  end

  describe '#propose_hypothesis' do
    it 'respects live capacity and separate ranking and report limits on an existing runner' do
      5.times { |index| client.propose_hypothesis(description: "h#{index}") }
      limits = { max_hypotheses: 3, most_confident_limit: 2, report_limit: 1 }
      Legion::Settings.with_overlay(extensions: { agentic: { inference: { hypothesis_testing: limits } } }) do
        client.propose_hypothesis(description: 'latest', prior: 0.9)
        expect(client.hypothesis_report[:total]).to eq(3)
        expect(client.hypothesis_report[:most_confident]).to contain_exactly(include(description: 'latest'))
        expect(client.most_confident_hypotheses[:count]).to eq(2)
        expect(client.most_confident_hypotheses(limit: 3)[:count]).to eq(3)
        expect(client.competing_hypotheses(domain: 'general')[:hypotheses].map { |row| row[:description] }).to eq(%w[h3 h4 latest])
      end
    end

    it 'keeps concurrent first proposals on a runner host in the same owner registry' do
      host = Object.new.extend(described_class)
      scope = { agent_id: 'agent', identity: 'owner' }
      proposals = Array.new(8) do |index|
        Thread.new { host.propose_hypothesis(description: "proposal #{index}", **scope) }
      end.map(&:value)

      expect(host.hypothesis_report(**scope)[:total]).to eq(proposals.size)
      expect(Object.new.extend(described_class).hypothesis_report(**scope)[:total]).to eq(0)
      expect(host.erase_partner!(**scope)).to eq(erased: true, count: proposals.size)
      expect(host.hypothesis_report(**scope)[:total]).to eq(0)
    end

    it 'returns a hypothesis_id uuid' do
      result = client.propose_hypothesis(description: 'water boils at 100C')
      expect(result[:hypothesis_id]).to match(/\A[0-9a-f-]{36}\z/)
    end

    it 'returns the description' do
      result = client.propose_hypothesis(description: 'gravity exists')
      expect(result[:description]).to eq('gravity exists')
    end

    it 'returns the domain' do
      result = client.propose_hypothesis(description: 'test', domain: 'physics')
      expect(result[:domain]).to eq('physics')
    end

    it 'defaults domain to general' do
      result = client.propose_hypothesis(description: 'test')
      expect(result[:domain]).to eq('general')
    end

    it 'returns status :proposed' do
      result = client.propose_hypothesis(description: 'test')
      expect(result[:status]).to eq(:proposed)
    end

    it 'returns a confidence_label' do
      result = client.propose_hypothesis(description: 'test', prior: 0.9)
      expect(result[:confidence_label]).to eq('certain')
    end

    it 'sets prior and posterior to the given prior' do
      result = client.propose_hypothesis(description: 'test', prior: 0.7)
      expect(result[:prior]).to eq(0.7)
      expect(result[:posterior]).to eq(0.7)
    end
  end

  describe '#test_hypothesis' do
    let(:proposed) { client.propose_hypothesis(description: 'testable') }

    it 'uses the configured prior, evidence weight and thresholds without reopening a concluded hypothesis on reload' do
      policy = { prior_default: 0.4, evidence_weight: 0.5, confirmation_threshold: 0.7, disconfirmation_threshold: 0.25 }
      id = Legion::Settings.with_overlay(extensions: { agentic: { inference: { hypothesis_testing: policy } } }) do
        expect(proposed[:prior]).to eq(0.4)
        other = client.propose_hypothesis(description: 'other', prior: 0.5)
        expect(client.test_hypothesis(hypothesis_id: other[:hypothesis_id], evidence_strength: 1, supporting: false))
          .to include(status: :disconfirmed, posterior: 0.25)
        expect(client.test_hypothesis(hypothesis_id: proposed[:hypothesis_id], evidence_strength: 1, evidence_id: 'initial'))
          .to include(status: :confirmed, posterior: 0.7)
        proposed[:hypothesis_id]
      end
      expect(client.evaluate_hypothesis(hypothesis_id: id)).to include(status: :confirmed, posterior: 0.7, evidence_count: 1)
      expect(client.test_hypothesis(hypothesis_id: id, evidence_id: 'initial', evidence_strength: 1)).to include(reason: :duplicate_evidence)
      expect(client.test_hypothesis(hypothesis_id: id, evidence_id: 'later', evidence_strength: 1)).to include(reason: :concluded)
    end

    it 'validates policy before consuming a new receipt' do
      id = proposed[:hypothesis_id]
      Legion::Settings.with_overlay(extensions: { agentic: { inference: { hypothesis_testing: { evidence_weight: -1 } } } }) do
        expect { client.test_hypothesis(hypothesis_id: id, evidence_id: 'test', evidence_strength: 1) }.to raise_error(ArgumentError, /evidence_weight/)
      end
      expect(client.test_hypothesis(hypothesis_id: id, evidence_id: 'test', evidence_strength: 1)).to include(evidence_count: 1, posterior: 0.55)
    end

    it 'rejects evidence at capacity without forgetting a previously counted receipt' do
      id = proposed[:hypothesis_id]
      client.test_hypothesis(hypothesis_id: id, evidence_id: 'receipt', evidence_strength: 0.5)
      Legion::Settings.with_overlay(extensions: { agentic: { inference: { hypothesis_testing: { max_receipts: 1 } } } }) do
        expect(client.test_hypothesis(hypothesis_id: id, evidence_id: 'next', evidence_strength: 0.5)).to include(reason: :capacity_reached)
        expect(client.test_hypothesis(hypothesis_id: id, evidence_id: 'receipt', evidence_strength: 0.5)).to include(reason: :duplicate_evidence)
      end
      expect(client.test_hypothesis(hypothesis_id: id, evidence_id: 'next', evidence_strength: 0.5)).to include(tested: true, evidence_count: 2)
    end

    it 'returns tested: true for a known hypothesis' do
      result = client.test_hypothesis(hypothesis_id: proposed[:hypothesis_id], evidence_strength: 0.5, supporting: true)
      expect(result[:tested]).to be true
    end

    it 'returns tested: false for an unknown id' do
      result = client.test_hypothesis(hypothesis_id: 'missing', evidence_strength: 0.5, supporting: true)
      expect(result[:tested]).to be false
      expect(result[:reason]).to eq(:not_found)
    end

    it 'includes updated posterior' do
      result = client.test_hypothesis(hypothesis_id: proposed[:hypothesis_id], evidence_strength: 1.0, supporting: true)
      expect(result[:posterior]).to be > proposed[:posterior]
    end

    it 'includes updated evidence_count' do
      result = client.test_hypothesis(hypothesis_id: proposed[:hypothesis_id], evidence_strength: 0.5, supporting: true)
      expect(result[:evidence_count]).to eq(1)
    end

    it 'rejects the replay or contradiction of a receipt while allowing new evidence' do
      id = proposed[:hypothesis_id]
      first = client.test_hypothesis(hypothesis_id: id, evidence_strength: 1.0, evidence_id: 'first')
      expect(client.test_hypothesis(hypothesis_id: id, evidence_strength: 1.0, evidence_id: 'first'))
        .to include(tested: false, reason: :duplicate_evidence)
      expect(client.test_hypothesis(hypothesis_id: id, evidence_strength: 1.0, evidence_id: 'first', supporting: false))
        .to include(tested: false, reason: :duplicate_evidence)
      expect(client.hypothesis(hypothesis_id: proposed[:hypothesis_id])[:hypothesis])
        .to include(evidence_count: 1, posterior: first[:posterior])
      expect(client.test_hypothesis(hypothesis_id: id, evidence_strength: 1.0, supporting: false, evidence_id: 'second'))
        .to include(tested: true, evidence_count: 2)
    end

    it 'does not treat a non-boolean signal as a positive grade' do
      result = client.test_hypothesis(hypothesis_id: proposed[:hypothesis_id], evidence_strength: 1.0, supporting: 'false')
      expect(result).to include(tested: false, reason: :invalid_evidence)
    end

    it 'uses one scoped hypothesis and receipt per owner even when a client is reused' do
      id = client.propose_hypothesis(agent_id: 'instance-A', identity: 'human', description: 'Will ask for proof')[:hypothesis_id]
      expect(client.hypothesis_report(agent_id: 'instance-B', identity: 'human')[:total]).to eq(0)
      expect(client.test_hypothesis(agent_id: 'instance-B', identity: 'human', hypothesis_id: id, evidence_strength: 1.0, evidence_id: 'reply'))
        .to include(reason: :not_found)
      expect(client.test_hypothesis(agent_id: 'instance-A', identity: 'human', hypothesis_id: id, evidence_strength: 1.0))
        .to include(reason: :missing_evidence_id)
      expect(client.test_hypothesis(agent_id: 'instance-A', identity: 'human', hypothesis_id: id, evidence_strength: 1.0, evidence_id: 'reply'))
        .to include(tested: true)
      expect(client.erase_partner!(agent_id: 'instance-B', identity: 'human')).to include(count: 0)
      expect(client.hypothesis(agent_id: 'instance-A', identity: 'human', hypothesis_id: id)).to include(found: true)
      expect(client.erase_partner!(agent_id: 'instance-A', identity: 'human')).to include(count: 1)
      expect(client.hypothesis(agent_id: 'instance-A', identity: 'human', hypothesis_id: id)).to include(found: false)
    end

    it 'includes status' do
      result = client.test_hypothesis(hypothesis_id: proposed[:hypothesis_id], evidence_strength: 0.5, supporting: true)
      expect(result.key?(:status)).to be true
    end

    it 'returns :confirmed status when posterior crosses threshold' do
      h = client.propose_hypothesis(description: 'high prior', prior: 0.79)
      result = client.test_hypothesis(hypothesis_id: h[:hypothesis_id], evidence_strength: 1.0, supporting: true)
      expect(result[:status]).to eq(:confirmed)
    end
  end

  describe '#evaluate_hypothesis' do
    it 'returns found: false for unknown id' do
      result = client.evaluate_hypothesis(hypothesis_id: 'ghost')
      expect(result[:found]).to be false
    end

    it 'returns found: true for known hypothesis' do
      h      = client.propose_hypothesis(description: 'evaluatable')
      result = client.evaluate_hypothesis(hypothesis_id: h[:hypothesis_id])
      expect(result[:found]).to be true
    end

    it 'confirms hypothesis when posterior is above threshold' do
      h = client.propose_hypothesis(description: 'high', prior: 0.9)
      result = client.evaluate_hypothesis(hypothesis_id: h[:hypothesis_id])
      expect(result[:status]).to eq(:confirmed)
    end
  end

  describe '#competing_hypotheses' do
    it 'returns hypotheses in the given domain' do
      client.propose_hypothesis(description: 'h1', domain: 'biology')
      client.propose_hypothesis(description: 'h2', domain: 'biology')
      client.propose_hypothesis(description: 'h3', domain: 'chemistry')
      result = client.competing_hypotheses(domain: 'biology')
      expect(result[:count]).to eq(2)
      expect(result[:domain]).to eq('biology')
    end

    it 'returns empty list for unrepresented domain' do
      result = client.competing_hypotheses(domain: 'astrology')
      expect(result[:count]).to eq(0)
      expect(result[:hypotheses]).to be_empty
    end
  end

  describe '#most_confident_hypotheses' do
    it 'returns hypotheses sorted by descending posterior' do
      client.propose_hypothesis(description: 'low',  prior: 0.2)
      client.propose_hypothesis(description: 'high', prior: 0.9)
      result = client.most_confident_hypotheses(limit: 2)
      expect(result[:hypotheses].first[:posterior]).to be >= result[:hypotheses].last[:posterior]
    end

    it 'respects the limit' do
      5.times { |i| client.propose_hypothesis(description: "h#{i}") }
      result = client.most_confident_hypotheses(limit: 3)
      expect(result[:count]).to be <= 3
    end
  end

  describe '#hypothesis_report' do
    it 'includes total, by_status, confirmation_rate, most_confident' do
      client.propose_hypothesis(description: 'reported')
      result = client.hypothesis_report
      expect(result.keys).to include(:total, :by_status, :confirmation_rate, :most_confident)
    end

    it 'counts total correctly' do
      3.times { |i| client.propose_hypothesis(description: "h#{i}") }
      expect(client.hypothesis_report[:total]).to eq(3)
    end
  end

  describe '#get_hypothesis' do
    it 'returns found: false for unknown id' do
      result = client.get_hypothesis(hypothesis_id: 'nope')
      expect(result[:found]).to be false
    end

    it 'returns found: true and hypothesis hash for known id' do
      h      = client.propose_hypothesis(description: 'gettable')
      result = client.get_hypothesis(hypothesis_id: h[:hypothesis_id])
      expect(result[:found]).to be true
      expect(result[:hypothesis][:id]).to eq(h[:hypothesis_id])
    end
  end
end
