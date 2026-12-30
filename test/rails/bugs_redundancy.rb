# frozen_string_literal: true

require 'json'
require 'open3'
require 'tmpdir'

Dir.mktmpdir('hgb-redundancy') do |root|
  Dir.mkdir("#{root}/app")
  File.write("#{root}/app/billing.rb", <<~'RUBY')
    raise 'the verifier executed the application'
    class Billing
      def quote(user)
        discount = calculate_discount(user)
        discount = default_discount
        discount
      end

      def retries
        attempts = 3
        attempts = 5
        attempts
      end

      def endpoint(host)
        domain = host.split(":").first
        port = host.split(":")[1]
        [domain, port]
      end

      def scores(signal)
        { main: signal.fetch(:scores)[DEFAULT], all: signal.fetch(:scores) }
      end

      def normalize(address)
        [address.strip.downcase, address.strip.downcase]
      end

      def ledger(owner)
        paid = Invoice.where(owner_id: owner, status: 'sensitive-state').order(:id).pluck(:id)
        audited = Invoice.where(owner_id: owner, status: 'sensitive-state').order(:id).pluck(:id)
        [paid, audited]
      end

      def relation(owner)
        invoices = Invoice.where(owner_id: owner)
        [invoices.count, invoices.count]
      end

      def by_reference(reference)
        [Invoice.find_by(reference: reference), Invoice.find_by(reference: reference)]
      end

      def failed_lookup
        invoice = 5
        invoice = raise('missing')
      end

      def pipeline(price)
        adjusted = price * 2
        adjusted = adjusted + 1
        adjusted
      end

      def seen_in_callback(items)
        price = 3
        items.each { |item| item.record(price) }
        price = 5
      end

      def observed_on_error
        discount = 0
        discount = calculate_discount!
      rescue StandardError
        discount
      end

      def conditional(flag, price)
        total = 5
        total = price * 2 if flag
        [total, price * 2]
      end

      def changed(price, replacement)
        first = price * 2
        price = replacement
        [first, price * 2]
      end

      def aliased(address)
        copy = address
        before = address.strip
        copy.replace('new')
        [before, address.strip]
      end

      def indirect_mutation(data)
        before = data.dig(:item, :price)
        refresh(data)
        [before, data.dig(:item, :price)]
      end

      def opaque(reader)
        [reader.read, reader.read, Time.now, Time.now]
      end

      def different_literals(owner)
        [Invoice.where(owner_id: owner, status: 'paid').count,
         Invoice.where(owner_id: owner, status: 'pending').count]
      end

      def lazy(owner)
        [Invoice.where(owner_id: owner), Invoice.where(owner_id: owner)]
      end

      def post_payment(owner)
        first = Invoice.find_by(owner_id: owner)
        Payment.create!(owner_id: owner)
        [first, Invoice.find_by(owner_id: owner)]
      end

      def changed_key(owner, other)
        first = Invoice.find_by(owner_id: owner)
        owner = other
        [first, Invoice.find_by(owner_id: owner)]
      end

      def nested(price)
        record(total = price * 2)
        total = price
      end
    end
  RUBY
  output, err, status = Open3.capture3(ARGV.fetch(0), 'verify', root, '--bugs', '--json')
  raise "#{output}\n#{err}" unless status.success?
  report = JSON.parse(output)
  raise report.inspect unless report.fetch('issues').empty?
  findings = report.fetch('findings').select { |f| %w[dead-store common-subexpression repeated-query].include?(f.fetch('kind')) }
  expected = {
    'quote' => 'dead-store', 'retries' => 'dead-store',
    'endpoint' => 'common-subexpression', 'scores' => 'common-subexpression', 'normalize' => 'common-subexpression',
    'ledger' => 'repeated-query', 'relation' => 'repeated-query', 'by_reference' => 'repeated-query'
  }
  raise findings.inspect unless findings.map { |f| f.values_at('method', 'kind') }.sort == expected.sort
  findings.each do |f|
    if %w[endpoint scores].include?(f.fetch('method'))
      raise f.inspect unless f.fetch('verdict') == 'PROVED' && f.fetch('detail').include?('normal return') && !f.fetch('evidence').empty?
    else
      raise f.inspect unless f.fetch('verdict') == 'REVIEW'
    end
  end
  by_method = findings.to_h { |f| [f.fetch('method'), f] }
  quote = by_method.fetch('quote')
  raise quote.inspect unless quote.fetch('line') == 4 && quote.fetch('trace').last.include?('L5') && quote.fetch('detail').include?('side effects')
  raise findings.inspect if by_method.fetch('retries').fetch('detail').include?('side effects')
  raise findings.inspect unless by_method.fetch('normalize').fetch('detail').include?('downcase')
  raise findings.inspect unless by_method.fetch('ledger').fetch('detail').include?('pluck')
  raise 'string literal leaked into finding' if findings.to_json.include?('sensitive-state')
end
