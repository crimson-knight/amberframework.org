require "../spec_helper"
require "../../src/channels/site_proof_channel"
require "../../src/sockets/site_socket"

private def site_visitor(output : IO::Memory) : SiteSocket
  request = HTTP::Request.new("GET", "/ws")
  response = HTTP::Server::Response.new(IO::Memory.new)
  SiteSocket.new(HTTP::WebSocket.new(output), HTTP::Server::Context.new(request, response))
end

private def deliver_probe(visitor : SiteSocket, document : String) : Nil
  message = Amber::WebSockets::Decoders::JsonDecoder.new.decode(document)
  SiteProofChannel.new("site:proof").handle_message(visitor, message)
end

# A browser reads the server's unmasked replies and masks its own writes.
private def browser_socket(output : IO::Memory) : HTTP::WebSocket
  output.rewind
  HTTP::WebSocket.new(HTTP::WebSocket::Protocol.new(output, masked: true))
end

describe SiteProofChannel do
  describe "#handle_message" do
    it "replies once for each page probe with the current number of connections" do
      output = IO::Memory.new
      visitor = site_visitor(output)
      probe = %({"event":"message","topic":"site:proof","subject":"site:probe","payload":{}})
      ready = %({"event":"site:ready","topic":"site:proof","payload":{"connections":"0"}})
      output.to_slice.should be_empty
      deliver_probe(visitor, probe)
      first_reply_end = output.pos
      output.to_slice.empty?.should be_false
      deliver_probe(visitor, %({"event":"message","topic":"site:proof","subject":"site:other"}))
      output.pos.should eq(first_reply_end)
      deliver_probe(visitor, probe)
      visitor_socket = browser_socket(output)
      visitor_socket.receive.should eq(ready)
      output.pos.should eq(first_reply_end)
      visitor_socket.receive.should eq(ready)
      output.pos.should eq(output.size)
    end

    context "at the boundary" do
      it "takes the subject from the top level even when the payload has another one" do
        output = IO::Memory.new
        visitor = site_visitor(output)
        deliver_probe(visitor, %({"event":"message","topic":"site:proof","subject":"site:probe","payload":{"subject":"other"}}))
        browser_socket(output).receive.should eq(%({"event":"site:ready","topic":"site:proof","payload":{"connections":"0"}}))
        output.pos.should eq(output.size)
      end
    end

    context "just past the boundary" do
      it "leaves a neighboring, missing or mistyped subject unanswered" do
        {
          %({"event":"message","topic":"site:proof","subject":"site:prob"}),
          %({"event":"message","topic":"site:proof","subject":"site:probex"}),
          %({"event":"message","topic":"site:proof","subject":""}),
          %({"event":"message","topic":"site:proof"}),
          %({"event":"message","topic":"site:proof","subject":null}),
          %({"event":"message","topic":"site:proof","subject":1}),
          %({"event":"message","topic":"site:proof","subject":true}),
          %({"event":"message","topic":"site:proof","subject":["site:probe"]}),
          %({"event":"message","topic":"site:proof","subject":{"subject":"site:probe"}}),
          %({"event":"message","topic":"site:proof","payload":{"subject":"site:probe"}}),
        }.each do |document|
          output = IO::Memory.new
          visitor = site_visitor(output)
          deliver_probe(visitor, document)
          output.to_slice.should be_empty, "Only the exact top-level site:probe subject gets a reply"
        end
      end
    end
  end
end
