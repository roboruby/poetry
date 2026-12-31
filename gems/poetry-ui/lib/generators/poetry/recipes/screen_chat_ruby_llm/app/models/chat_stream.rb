# frozen_string_literal: true

# installed by the poetry `screen-chat-ruby-llm` recipe - this file is
# yours. What a chat's open pages are told while a turn runs.
#
# Everything goes down the chat's one Turbo stream, in the order it
# happened: a message's row, the same row again as a reply's text grows,
# and the composer's action slot. The slot is never drawn by a form's
# answer, so an answer and a broadcast cannot cross and leave Stop on
# screen.
class ChatStream
  include ActionView::RecordIdentifier

  # Seconds between two drawings of one element. Action Cable hands each
  # broadcast to a pool of threads, so two sent in the same instant can
  # arrive in either order, and the older one would stay on the page.
  GAP = 0.05

  def initialize(chat)
    @chat = chat
    @drawn = {}
  end

  # A message's row at the end of the transcript: with the text a reply
  # has so far (text:, streaming: true), or with what is stored. Turbo
  # replaces a row the transcript already holds under the same id, so
  # this both adds a row and redraws it, and a page that began listening
  # after the row first went out gets it with the next frame.
  def show(message, text: nil, streaming: false)
    spaced(dom_id(message)) do
      Turbo::StreamsChannel.broadcast_append_to(@chat, target: "chat-thread-messages", partial: "messages/message",
                                                       locals: { message: message, text: text, streaming: streaming })
    end
  end

  def remove(message)
    spaced(dom_id(message)) { Turbo::StreamsChannel.broadcast_remove_to(@chat, target: dom_id(message)) }
  end

  # How a turn ended when it did not end with a reply: a stop, a failure.
  # The line is stored on the message it follows and that row is drawn
  # again, so a reload shows it where it was.
  def note(message, text)
    return if message.nil?

    message.update!(note: text)
    show(message)
  end

  # The composer's action slot, as the chat's record stands.
  def action
    spaced("chat-action") do
      Turbo::StreamsChannel.broadcast_replace_to(@chat, target: "chat-action", partial: "chats/composer_action",
                                                        locals: { status: @chat.composer_status })
    end
  end

  private

  # Sends what redraws an element, GAP after it was last drawn.
  def spaced(element)
    early = @drawn.key?(element) ? GAP - (now - @drawn[element]) : 0
    sleep(early) if early.positive? && !Rails.env.test?
    yield
  ensure
    @drawn[element] = now
  end

  def now
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
