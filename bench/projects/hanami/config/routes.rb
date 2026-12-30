require 'hanami/routes'

module Deposits
  class Routes < Hanami::Routes
    get '/deposits/:cents', to: 'deposits.show'
  end
end
