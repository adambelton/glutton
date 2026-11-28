class AboutController < ApplicationController
  allow_unauthenticated_access only: :show

  def show
    render Views::Identity::About.new
  end
end
