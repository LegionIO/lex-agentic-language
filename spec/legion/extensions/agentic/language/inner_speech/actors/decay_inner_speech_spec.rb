# frozen_string_literal: true

# The standalone suite loads the common Every actor double in spec_helper.
$LOADED_FEATURES << 'legion/extensions/actors/every'

require_relative '../../../../../../../lib/legion/extensions/agentic/language/inner_speech/actors/decay_inner_speech'

RSpec.describe Legion::Extensions::Agentic::Language::InnerSpeech::Actor::DecayInnerSpeech do
  subject(:actor) { described_class.new }

  describe '#runner_class' do
    it do
      expect(actor.runner_class).to eq(
        Legion::Extensions::Agentic::Language::InnerSpeech::Runners::InnerSpeech
      )
    end
  end

  describe '#runner_function' do
    it { expect(actor.runner_function).to eq 'update_inner_speech' }
  end

  describe '#time' do
    it { expect(actor.time).to eq 60 }

    it 'honors the Language interval for fractional and integral schedules' do
      [0.25, 17].each do |seconds|
        Legion::Settings.with_overlay(extensions: { agentic: { language: { inner_speech: { decay_interval_seconds: seconds } } } }) do
          expect(actor.time).to eq(seconds)
        end
      end
      expect(actor.time).to eq(60)
    end

    it 'rejects invalid schedules before a timer is armed' do
      [nil, true, '20', 0, -1, Float::NAN, Float::INFINITY, Complex(1, 2)].each do |seconds|
        Legion::Settings.with_overlay(extensions: { agentic: { language: { inner_speech: { decay_interval_seconds: seconds } } } }) do
          expect { actor.time }.to raise_error(ArgumentError, /inner_speech.decay_interval_seconds/)
        end
      end
    end
  end

  describe '#run_now?' do
    it { expect(actor.run_now?).to be false }
  end

  describe '#use_runner?' do
    it { expect(actor.use_runner?).to be false }
  end

  describe '#check_subtask?' do
    it { expect(actor.check_subtask?).to be false }
  end

  describe '#generate_task?' do
    it { expect(actor.generate_task?).to be false }
  end
end
