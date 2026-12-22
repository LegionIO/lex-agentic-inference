# frozen_string_literal: true

require 'legion/extensions/agentic/inference/prediction/client'

RSpec.describe Legion::Extensions::Agentic::Inference::Prediction::Runners::Prediction do
  let(:client) { Legion::Extensions::Agentic::Inference::Prediction::Client.new(prediction_stores: {}) }

  describe 'per-identity isolation' do
    it 'predictions for identity X are not visible to identity Y' do
      result_x = client.predict(mode: :fault_localization, identity: 'alice')
      result_y = client.prediction(prediction_id: result_x[:prediction_id], identity: 'bob')
      expect(result_y[:found]).to be false
    end

    it 'accuracy for X is independent of Y outcomes' do
      3.times do
        pred = client.predict(mode: :fault_localization, identity: 'alice')
        client.resolve_prediction(prediction_id: pred[:prediction_id], outcome: :correct, identity: 'alice')
      end
      3.times do
        pred = client.predict(mode: :fault_localization, identity: 'bob')
        client.resolve_prediction(prediction_id: pred[:prediction_id], outcome: :incorrect, identity: 'bob')
      end

      acc_alice = client.prediction_accuracy(identity: 'alice')
      acc_bob = client.prediction_accuracy(identity: 'bob')

      expect(acc_alice[:accuracy]).to eq(1.0)
      expect(acc_bob[:accuracy]).to eq(0.0)
    end

    it 'pending count for X does not include Y predictions' do
      client.predict(mode: :fault_localization, identity: 'alice')
      pred_bob = client.predict(mode: :fault_localization, identity: 'bob')
      client.resolve_prediction(prediction_id: pred_bob[:prediction_id], outcome: :correct, identity: 'bob')

      alice_pending = client.pending_predictions(identity: 'alice')
      bob_pending = client.pending_predictions(identity: 'bob')

      expect(alice_pending[:count]).to eq(1)
      expect(bob_pending[:count]).to eq(0)
    end
  end

  describe 'explicitly shared runtime state' do
    let(:identity) { SecureRandom.uuid }
    let(:other_identity) { SecureRandom.uuid }
    let(:stores) { {} }
    let(:producer) { Legion::Extensions::Agentic::Inference::Prediction::Client.new(prediction_stores: stores) }
    let(:consumer) { Legion::Extensions::Agentic::Inference::Prediction::Client.new(prediction_stores: stores) }

    after do
      producer.erase_partner!(identity: identity)
      producer.erase_partner!(identity: other_identity)
    end

    it 'resolves a client prediction through separate runner instances without crossing identities' do
      prediction = producer.predict(mode: :functional_mapping, confidence: 0.9, identity: identity)
      other = producer.predict(mode: :functional_mapping, identity: other_identity)

      expect(consumer.pending_predictions(identity: identity)[:predictions].map { |entry| entry[:prediction_id] })
        .to eq([prediction[:prediction_id]])
      expect(consumer.resolve_prediction(prediction_id: prediction[:prediction_id], outcome: :incorrect,
                                         identity: other_identity)).to include(resolved: false, reason: :not_found)

      resolver = Legion::Extensions::Agentic::Inference::Prediction::Client.new(prediction_stores: stores)
      resolver.resolve_prediction(prediction_id: prediction[:prediction_id], outcome: :correct, identity: identity)

      expect(producer.prediction_accuracy(identity: identity)).to eq(accuracy: 1.0, total_outcomes: 1)
      expect(producer.pending_predictions(identity: identity)[:predictions]).to be_empty
      expect(consumer.get_prediction(prediction_id: other[:prediction_id], identity: other_identity)[:prediction])
        .to include(status: :pending)
      consumer.erase_partner!(identity: identity)
      expect(producer.prediction(prediction_id: prediction[:prediction_id], identity: identity)[:found]).to be false
    end
  end

  describe 'isolated agent histories' do
    it 'retains every concurrent first prediction on a host with no client constructor' do
      host = Object.new.extend(described_class)
      scope = { agent_id: 'agent', identity: 'reader' }
      ready = Queue.new
      start = Queue.new
      jobs = Array.new(8) do
        Thread.new do
          ready << true
          start.pop
          host.predict(mode: :functional_mapping, **scope).fetch(:prediction_id)
        end
      end
      jobs.size.times { ready.pop }
      start.close
      ids = jobs.map(&:value)

      expect(host.pending_predictions(**scope)[:predictions].map { |row| row[:prediction_id] }).to match_array(ids)
      expect(host.erase_partner!(**scope)).to include(predictions_erased: ids.size)
      expect(host.pending_predictions(**scope)).to include(count: 0)
    end

    it 'keeps separate default clients isolated for the same scoped and unscoped owner' do
      producer = Legion::Extensions::Agentic::Inference::Prediction::Client.new
      reader = Legion::Extensions::Agentic::Inference::Prediction::Client.new

      [{}, { agent_id: 'agent-a', identity: 'person' }].each do |scope|
        id = producer.predict(mode: :functional_mapping, **scope).fetch(:prediction_id)
        expect(reader.get_prediction(prediction_id: id, **scope)).to eq(found: false)
        expect(reader.resolve_prediction(prediction_id: id, outcome: :incorrect, **scope)).to eq(resolved: false, reason: :not_found)
        expect(producer.prediction(prediction_id: id, **scope).fetch(:prediction)).to include(status: :pending)
      end
    end

    it 'isolates two runner hosts even if both see the same person and omit their agent ID' do
      producer = Object.new.extend(described_class)
      reader = Object.new.extend(described_class)
      id = producer.predict(mode: :counterfactual, identity: 'person', context: { signal: 'private' })[:prediction_id]

      expect(reader.prediction(identity: 'person', prediction_id: id)).to eq(found: false)
      expect(reader.pending_predictions(identity: 'person')).to include(count: 0)
      expect(producer.prediction(identity: 'person', prediction_id: id)).to include(found: true)
    end

    it 'does not share, resolve or erase another agents predictions for the same human' do
      a = client.predict(agent_id: 'A', identity: 'person', mode: :counterfactual, context: { signal: 'alpha' })[:prediction_id]
      b = client.predict(agent_id: 'B', identity: 'person', mode: :counterfactual, context: { signal: 'beta' })[:prediction_id]
      expect(client.pending_predictions(agent_id: 'A', identity: 'person')[:predictions].map { |p| p[:prediction_id] }).to eq([a])
      expect(client.prediction(agent_id: 'B', identity: 'person', prediction_id: a)).to eq(found: false)
      expect(client.prediction(identity: 'person', prediction_id: a)).to eq(found: false)
      expect(client.resolve_prediction(agent_id: 'B', identity: 'person', prediction_id: a, outcome: :correct))
        .to include(resolved: false, reason: :not_found)
      expect(client.resolve_prediction(agent_id: 'A', identity: 'person', prediction_id: a, outcome: :incorrect)).to include(resolved: true)
      expect(client.prediction_accuracy(agent_id: 'B', identity: 'person')[:total_outcomes]).to eq(0)
      expect(client.erase_partner!(agent_id: 'A', identity: 'person')).to include(erased: true, predictions_erased: 1)
      expect(client.erase_partner!(agent_id: 'A', identity: 'person')).to include(erased: true, predictions_erased: 0)
      expect(client.prediction(agent_id: 'B', identity: 'person', prediction_id: b)).to include(found: true)
    end

    it 'keeps a wrong prediction from changing another domains accuracy or output' do
      first = client.predict(agent_id: 'A', identity: 'person', mode: :functional_mapping, domain: 'review')[:prediction_id]
      second = client.predict(agent_id: 'A', identity: 'person', mode: :functional_mapping, context: { domain: 'planning' })[:prediction_id]
      client.resolve_prediction(agent_id: 'A', identity: 'person', prediction_id: first, outcome: :correct)
      client.resolve_prediction(agent_id: 'A', identity: 'person', prediction_id: second, outcome: :incorrect)
      expect(client.prediction_accuracy(agent_id: 'A', identity: 'person', domain: 'review')).to eq(accuracy: 1.0, total_outcomes: 1)
      expect(client.prediction_accuracy(agent_id: 'A', identity: 'person', domain: :planning)).to eq(accuracy: 0.0, total_outcomes: 1)
      expect(client.prediction_accuracy(agent_id: 'A', identity: 'person', domain: 'other')).to eq(accuracy: 0.0, total_outcomes: 0)
      next_prediction = client.predict(agent_id: 'A', identity: 'person', mode: :functional_mapping, domain: 'planning')
      expect(next_prediction[:resolved].map { |row| row[:prediction_id] }).to eq([second])
    end

    it 'does not publish a private outcome through the unscoped memory hook' do
      allow(client).to receive(:record_outcome_trace)
      id = client.predict(agent_id: 'A', identity: 'person', mode: :functional_mapping)[:prediction_id]
      client.resolve_prediction(agent_id: 'A', identity: 'person', prediction_id: id, outcome: :correct)
      expect(client).not_to have_received(:record_outcome_trace)
    end

    it 'compares actual evidence with the pre-registered claim, including false observations' do
      context = { prediction_claim: { expected_outcome: false } }
      id = client.predict(agent_id: 'A', identity: 'person', mode: :functional_mapping, context: context)[:prediction_id]
      context[:prediction_claim][:expected_outcome] = true
      client.pending_predictions(agent_id: 'A', identity: 'person')[:predictions].first[:context][:prediction_claim][:expected_outcome] = true
      expect(client.resolve_prediction(agent_id: 'A', identity: 'person', prediction_id: id, outcome: :correct, actual: true))
        .to include(resolved: false, reason: :contradictory_outcome)
      expect(client.resolve_prediction(agent_id: 'A', identity: 'person', prediction_id: id, outcome: :incorrect, actual: false))
        .to include(resolved: false, reason: :contradictory_outcome)
      expect(client.resolve_prediction(agent_id: 'A', identity: 'person', prediction_id: id, outcome: :correct, actual: {}))
        .to include(resolved: false)
      expect(client.resolve_prediction(agent_id: 'A', identity: 'person', prediction_id: id, outcome: :correct,
                                       actual: { observed_outcome: false }))
        .to include(resolved: true)
      expect(client.prediction_accuracy(agent_id: 'A', identity: 'person')).to eq(accuracy: 1.0, total_outcomes: 1)
    end

    it 'discards late feedback without counting silence as a wrong prediction' do
      now = Time.now.utc
      id = client.predict(agent_id: 'A', identity: 'person', mode: :functional_mapping)[:prediction_id]
      allow(Time).to receive(:now).and_return(now + 3601)
      expect(client.resolve_prediction(agent_id: 'A', identity: 'person', prediction_id: id, outcome: :correct))
        .to include(resolved: false, reason: :expired)
      expect(client.prediction_accuracy(agent_id: 'A', identity: 'person')).to eq(accuracy: 0.0, total_outcomes: 0)
      expect(client.pending_predictions(agent_id: 'A', identity: 'person')).to include(count: 0)
      expect(client.predict(agent_id: 'A', identity: 'person', mode: :functional_mapping)).to include(error_rate: nil, rolling_accuracy: nil)
    end

    it 'does not accept a conflicting exchange or person inside an otherwise valid receipt' do
      id = client.predict(agent_id: 'A', identity: 'person', mode: :functional_mapping, context: { exchange_id: 'request-1' })[:prediction_id]
      expect(client.resolve_prediction(agent_id: 'A', identity: 'person', prediction_id: id, outcome: :expired,
                                       actual: { exchange_id: 'unrelated' }))
        .to include(resolved: false, reason: :scope_mismatch)
      expect(client.resolve_prediction(agent_id: 'A', identity: 'person', prediction_id: id, outcome: :correct,
                                       actual: { exchange_id: 'unrelated' }))
        .to include(resolved: false, reason: :scope_mismatch)
      expect(client.resolve_prediction(agent_id: 'A', identity: 'person', prediction_id: id, outcome: :correct, actual: { identity: 'other' }))
        .to include(resolved: false, reason: :scope_mismatch)
      expect(client.resolve_prediction(agent_id: 'A', identity: 'person', prediction_id: id, outcome: :correct, actual: { 'agent_id' => 'B' }))
        .to include(resolved: false, reason: :scope_mismatch)
      expect(client.resolve_prediction(agent_id: 'A', identity: 'person', prediction_id: id, outcome: :correct,
                                       actual: { exchange_id: 'request-1' }))
        .to include(resolved: true)
    end
  end

  describe '#erase_partner!' do
    it 'removes all predictions and outcomes for the identity' do
      3.times do
        pred = client.predict(mode: :fault_localization, identity: 'alice')
        client.resolve_prediction(prediction_id: pred[:prediction_id], outcome: :correct, identity: 'alice')
      end

      result = client.erase_partner!(identity: 'alice')
      expect(result[:erased]).to be true
      expect(result[:identity]).to eq('alice')

      expect(client.pending_predictions(identity: 'alice')[:count]).to eq(0)
      expect(client.prediction_accuracy(identity: 'alice')[:total_outcomes]).to eq(0)
    end

    it 'does not affect a different identity after erase' do
      3.times { client.predict(mode: :fault_localization, identity: 'bob') }
      client.erase_partner!(identity: 'alice')

      expect(client.pending_predictions(identity: 'bob')[:count]).to eq(3)
    end
  end

  describe '#client responds to erase_partner!' do
    it 'responds to erase_partner!' do
      expect(client).to respond_to(:erase_partner!)
    end
  end
end
