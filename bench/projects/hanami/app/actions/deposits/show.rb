require 'hanami/action'

module Deposits
  module Actions
    module Deposits
      class Show < Hanami::Action
        def handle(request, response)
          result = quote(request.params[:cents], request.params[:months])
          response.status = result ? 200 : 422
          response.body = result || 'invalid'
        end
      end
    end
  end
end
