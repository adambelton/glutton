class DashboardController < ApplicationController
  def show
    response.headers["Cache-Control"] = "no-store"
    render Views::Dashboard::Show.new(overview: Views::Dashboard::Overview.for(viewer: current_user))
  end
end
