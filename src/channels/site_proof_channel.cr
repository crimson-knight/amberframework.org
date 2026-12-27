# Reports live connections to the home page.
class SiteProofChannel < Amber::WebSockets::Channel
  TOPIC = "site:proof"

  # Replies to the page's top-level probe. The abstract channel supplies the
  # socket and message types. The typed decoder keeps subject in json_unmapped.
  def handle_message(client_socket, msg) : Nil
    fields = msg.responds_to?(:json_unmapped) ? msg.json_unmapped : msg
    return unless fields["subject"]? == "site:probe"

    client_socket.socket.send({
      "event"   => "site:ready",
      "topic"   => TOPIC,
      "payload" => {"connections" => presence_count.to_s},
    }.to_json)
  end

  def after_join(client_socket)
    self.class.broadcast_to(
      TOPIC,
      "site:ready",
      {"connections" => presence_count.to_s}
    )
  end

  def after_leave(client_socket)
    self.class.broadcast_to(
      TOPIC,
      "site:presence",
      {"connections" => presence_count.to_s}
    )
  end
end
