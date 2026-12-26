# Finds cinemas around a place, a postcode or a point. The location only ever
# lives in the page address.
class CinemasController < ApplicationController
  before_action :authenticate_user!

  def index
    @text = text_param(:q)
    @radius = NearbyCinemasQuery.radius(params[:radius])
    found = locate
    @location = found.best
    @others = found.others
    @cinemas = NearbyCinemasQuery.new(latitude: @location.latitude, longitude: @location.longitude, radius: @radius).results if @location
    @followed_ids = current_user.followed_cinemas.ids
    @message = message
  rescue Postcodes::Error => error
    Rails.logger.error("Postcode lookup failed: #{error.message}")
    refuse "Postcode search isn't available right now. Try a town or city."
  rescue ArgumentError
    refuse "That point can't be searched."
  end

  private

  # Search text wins over a point left from the last search.
  def locate
    return Locations::Search.call(@text) if @text.present?
    return Locations::Found.new(best: nil, others: []) if params[:lat].blank? && params[:lng].blank?

    point = Location.new(label: text_param(:place).presence || "the chosen point", latitude: params[:lat], longitude: params[:lng])
    Locations::Found.new(best: point, others: [])
  end

  def message
    if @text.present? && !@location && @others.empty? then "No UK place or postcode matches that."
    elsif @cinemas&.empty? then "There are no cinemas within #{helpers.pluralize(@radius, "mile")}."
    end
  end

  def refuse(message)
    @message = message
    @others = []
    @location = @cinemas = nil
  end

  # Anything but plain text, such as nested parameters, counts as blank.
  def text_param(name) = params[name].is_a?(String) ? params[name].strip : ""
end
