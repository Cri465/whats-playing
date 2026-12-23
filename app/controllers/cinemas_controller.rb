# Finds cinemas around a place, a postcode or a point. The location only ever
# lives in the page address.
class CinemasController < ApplicationController
  before_action :authenticate_user!

  def index
    @text = text_param(:q)
    @radius = NearbyCinemasQuery.radius(params[:radius])
    @locations = locations
    @location = @locations.first if @locations.one?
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
  def locations
    return Locations::Search.call(@text) if @text.present?
    return [] if params[:lat].blank? && params[:lng].blank?

    [ Location.new(label: text_param(:place).presence || "the chosen point", latitude: params[:lat], longitude: params[:lng]) ]
  end

  def message
    if @text.present? && @locations.empty? then "No UK place or postcode matches that."
    elsif @cinemas&.empty? then "There are no cinemas within #{helpers.pluralize(@radius, "mile")}."
    end
  end

  def refuse(message)
    @message = message
    @locations = []
    @location = @cinemas = nil
  end

  # Anything but plain text, such as nested parameters, counts as blank.
  def text_param(name) = params[name].is_a?(String) ? params[name].strip : ""
end
