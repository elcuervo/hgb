require 'bundler/setup'
require 'sinatra/base'
require_relative 'quote'

class Deposits < Sinatra::Base
  get '/deposits/:cents' do
    content_type 'text/plain'
    quote(params[:cents], params[:months]) || halt(422, 'invalid')
  end
end

APP = Deposits
require_relative 'requests'
