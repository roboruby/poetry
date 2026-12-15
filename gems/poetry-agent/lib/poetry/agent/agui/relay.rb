# frozen_string_literal: true

require "json"

module Poetry
  module Agent
    module AGUI
      # Turns transcript changes into Turbo Streams. The host supplies the
      # row renderer (its own partial or component: a message and its
      # version in, the row's HTML out - the row must carry
      # `data-version`), the target id scheme, and the container new rows
      # append to. The relay stays view-free.
      #
      # Client tools ride the same channel: when a run ends with tool
      # calls the browser must execute, {#client_tool_streams} appends
      # one bridge element per call; the `poetry--agent--agui-client-tool`
      # controller executes it through the registrar and POSTs the result
      # to the continue URL, whose response streams the next run.
      #
      # @example Streaming a run into a page
      #   relay = Poetry::Agent::AGUI::Relay.new(transcript: transcript, container: "chat-messages",
      #                                          render: ->(message, version) { render_row(message, version) },
      #                                          pipeline: nil) # the client hands it verified events
      #   client.run(input) { |event| relay.apply(event).each { |stream| write(TurboStream.sse(stream)) } }
      class Relay
        # The bridge controller's identifier.
        CLIENT_TOOL_CONTROLLER = "poetry--agent--agui-client-tool"

        # The transcript the relay renders.
        # @return [Transcript]
        attr_reader :transcript

        # A relay over a transcript, with the row renderer, container, target and stream action.
        # @param transcript [Transcript]
        # @param render [#call] `(message, version) -> String` the row HTML
        # @param container [String, nil] the id new rows append to (nil: replace only)
        # @param target [#call] `(message) -> String` the row's element id
        # @param action [String] the stream action for updates (`vreplace` by default)
        # @param append_render [#call, nil] `(message, version) -> String` the HTML a
        #   first appearance appends - the row inside its list wrapper (a scroller
        #   item); defaults to `render`
        # @param morph [Boolean] update a row by morphing it (the stream's
        #   `method="morph"`) instead of replacing the element
        # @param remove_targets [#call, nil] `(id) -> String` a CSS selector for what a
        #   message the transcript dropped (a snapshot renamed or left it out) takes
        #   off the page - the list wrapper around its row; defaults to the row itself
        # @param pipeline [Pipeline, nil] what raw events pass through before the
        #   transcript (a strict {Pipeline} by default); nil when the events arrive
        #   verified already, from {Client#run}
        def initialize(transcript:, render:, container: nil, target: ->(message) { "row-#{message.id}" }, # rubocop:disable Metrics/ParameterLists
                       action: "vreplace", append_render: nil, morph: false, remove_targets: nil,
                       pipeline: Pipeline.new)
          @transcript = transcript
          @pipeline = pipeline
          @render = render
          @append_render = append_render || render
          @container = container
          @target = target
          @action = action
          @morph = morph
          @remove_targets = remove_targets
          @seen = {}
        end

        # Applies an event and answers the Turbo Streams it produced: an
        # append for a message's first appearance (when a container is
        # set), the update action for every change, a removal for a row a
        # snapshot dropped. The event goes through the relay's pipeline first.
        #
        # @param event [Hash] a raw wire event (a verified one when the relay has no pipeline)
        # @return [Array<String>]
        # @raise [ProtocolError] for a stream the pipeline rejects
        def apply(event)
          events = @pipeline ? @pipeline.push(event) : [event]
          events.flat_map { |verified| @transcript.apply(verified) }.uniq.filter_map { |id| stream_for(id) }
        rescue ProtocolError => e
          # What preceded the failure was delivered: the transcript holds it,
          # so a page re-rendered from the transcript shows it.
          e.events.each { |verified| @transcript.apply(verified) }
          raise
        end

        # The end of the stream: closes the pipeline, which synthesizes nothing.
        # A run the stream broke off in is truncated ({Transcript#truncate}), so
        # its rows stop reading as running.
        #
        # @return [Array<String>] the streams that re-render what the truncation closed
        def finish
          return [] unless @pipeline

          @pipeline.finish
          return [] unless @pipeline.truncated?

          @transcript.truncate.filter_map { |id| stream_for(id) }
        end

        # The pipeline raw events pass through, nil when they arrive verified.
        #
        # @return [Pipeline, nil]
        attr_reader :pipeline

        # Marks message ids the page already renders, so their next change
        # is an update rather than an append (server-rendered history).
        #
        # @param ids [Array<String>]
        # @return [self]
        def mark_seen(*ids)
          ids.flatten.each { |id| @seen[id.to_s] = true }
          self
        end

        # The stream for one message id: an append or an update, a removal when
        # the transcript dropped a message the page shows, nil when it is unknown.
        #
        # @param id [String]
        # @return [String, nil]
        def stream_for(id)
          message = @transcript.message(id)
          return removal(id) unless message

          first = !@seen[id]
          @seen[id] = true
          return TurboStream.append(@container, @append_render.call(message, message.version)) if @container && first

          TurboStream.build(@action, @target.call(message), @render.call(message, message.version),
                            method: @morph ? "morph" : nil)
        end

        # Bridge elements for every pending client tool call. A call to a tool
        # declared to ask first (`client_tools: [{ name:, confirm: true }]`)
        # waits inside the host's approval prompt: its Approve control carries
        # `data-action="poetry--agent--agui-client-tool#approve"` and its Deny
        # control `...#deny`. Deny posts `{ toolCallId, name, declined: true }`;
        # answer it with {Transcript#decline_client_tool}.
        #
        # @param continue_url [String] where the browser POSTs `{ toolCallId, name, content, error }`
        # @param container [String] the element the bridge elements append to
        # @param approval [#call, nil] `(pending) -> String` the prompt HTML for a call that asks first
        # @return [Array<String>]
        # @raise [ArgumentError] when a call asks first and no approval renderer is given
        def client_tool_streams(continue_url:, container: @container, approval: nil)
          @transcript.pending_client_tools.map do |pending|
            call = { "toolCallId" => pending[:tool_call_id], "name" => pending[:name], "args" => pending[:input] || {} }
            if pending[:confirm] && approval.nil?
              raise ArgumentError,
                    "#{pending[:name]} asks the user first: pass client_tool_streams an approval: renderer"
            end

            id = TurboStream.escape(pending[:tool_call_id])
            attributes = "id=\"agui-client-tool-#{id}\" data-controller=\"#{CLIENT_TOOL_CONTROLLER}\" " \
                         "data-#{CLIENT_TOOL_CONTROLLER}-call-value=\"#{TurboStream.escape(JSON.generate(call))}\" " \
                         "data-#{CLIENT_TOOL_CONTROLLER}-url-value=\"#{TurboStream.escape(continue_url)}\""
            element = if pending[:confirm]
                        confirm = "data-#{CLIENT_TOOL_CONTROLLER}-confirm-value=\"true\""
                        "<div #{attributes} #{confirm}>#{approval.call(pending)}</div>"
                      else
                        "<div #{attributes} hidden></div>"
                      end
            TurboStream.append(container, element)
          end
        end

        private

        # The stream that takes a dropped message's row off the page, once.
        def removal(id)
          return nil unless @seen.delete(id)

          return TurboStream.remove_all(@remove_targets.call(id)) if @remove_targets

          TurboStream.remove(@target.call(Transcript::Message.new(id: id)))
        end
      end
    end
  end
end
