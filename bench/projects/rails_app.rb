require 'bundler/setup'
require 'rails'
require 'action_controller/railtie'
require_relative 'quote'

class Deposits < Rails::Application
  config.load_defaults 8.1
  config.root = __dir__
  config.api_only = true
  config.eager_load = false
  config.secret_key_base = 'deposits-benchmark-only-' * 4
  config.logger = Logger.new(nil)
end

class DepositsController < ActionController::API
  def show
    result = quote(params[:cents], params[:months])
    render plain: result || 'invalid', status: result ? 200 : 422
  end
end

Deposits.initialize!
Deposits.routes.draw do
  get '/deposits/:cents', to: 'deposits#show'
end
APP = Rails.application
require_relative 'requests'
