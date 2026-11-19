# frozen_string_literal: true

require "test_helper"
require "socket"
require "tmpdir"

module Poetry
  module Core
    class ScreenshotTest < Minitest::Test
      def shots(**) = Screenshot.new(base: "http://localhost:3000", **)

      def test_a_path_is_read_against_the_app_and_only_this_machines_addresses_are_taken
        assert_equal "http://localhost:3000/orders?page=2", shots.address("/orders?page=2").to_s
        assert_equal "http://localhost:3000/orders", shots.address("orders").to_s
        assert_equal "http://127.0.0.1:4000/", shots.address("http://127.0.0.1:4000/").to_s
        assert_equal "http://shop.localhost:3000/", shots.address("http://shop.localhost:3000/").to_s

        ["https://example.com/", "http://169.254.169.254/latest", "file:///etc/passwd", ""].each do |elsewhere|
          error = assert_raises(Screenshot::Error) { shots.address(elsewhere) }

          assert_match(/only a page of the app on this machine|say which page/, error.message)
        end
      end

      def test_nothing_answering_says_to_start_the_app
        port = TCPServer.open("127.0.0.1", 0) { |server| server.addr[1] }
        error = assert_raises(Screenshot::Error) { Screenshot.new(base: "http://127.0.0.1:#{port}").take("/orders") }

        assert_equal "screenshot: nothing is answering at http://127.0.0.1:#{port} - start the app (bin/dev), or " \
                     "pass the address it runs on", error.message
      end

      def test_no_browser_says_how_to_name_one
        error = assert_raises(Screenshot::Error) { Screenshot.new(browser: "/nowhere/chrome").browser }

        assert_includes error.message, "set POETRY_CHROME to its path"
      end

      # The real thing, where a browser is installed: a page served on this
      # machine comes back as a picture of the size asked for. Left out on
      # CI's default job, which has no browser to promise.
      def test_a_running_page_comes_back_as_a_picture
        skip "no browser on this machine" unless ENV["CI"].nil? && browser?

        Dir.mktmpdir do |dir|
          server = TCPServer.open("127.0.0.1", 0)
          body = "<!doctype html><title>Orders</title><h1>Orders</h1>"
          thread = Thread.new do
            loop do
              client = server.accept
              # The tool first knocks without speaking, to see that the app
              # is up: a caller that says nothing gets nothing.
              asked = begin
                client.readpartial(4096)
              rescue EOFError
                nil
              end
              if asked
                client.write("HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: #{body.bytesize}\r\n" \
                             "Connection: close\r\n\r\n#{body}")
              end
              client.close
            end
          rescue IOError
            nil
          end
          shot = Screenshot.new(base: "http://127.0.0.1:#{server.addr[1]}", out_dir: dir).take("/orders", width: 640,
                                                                                                          height: 400)

          assert_equal File.join(dir, "orders.png"), shot.path
          assert_equal [640, 400], File.binread(shot.path)[16, 8].unpack("NN"), "the PNG's own header gives its size"
        ensure
          server&.close
          thread&.kill
        end
      end

      private

      def browser?
        Screenshot.new.browser
        true
      rescue Screenshot::Error
        false
      end
    end
  end
end
