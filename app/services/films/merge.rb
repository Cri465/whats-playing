module Films
  # Folds one film into another: everything attached to `from` moves to `into`, then `from` goes.
  class Merge
    def self.call(from:, into:) = new(from, into).call

    def initialize(from, into)
      @from = from
      @into = into
    end

    def call
      Film.transaction do
        @from.lock!
        Release.where(film_id: @from.id).update_all(film_id: @into.id)
        FilmIdentifier.where(film_id: @from.id).update_all(film_id: @into.id)
        FilmAlias.where(film_id: @from.id).update_all(film_id: @into.id)
        move_follows
        FilmCandidate.where(film_id: @from.id).delete_all
        @from.reload.destroy!
      end
      @into
    end

    private

    def move_follows
      UserFilm.where(film_id: @from.id, user_id: UserFilm.where(film_id: @into.id).select(:user_id)).delete_all
      UserFilm.where(film_id: @from.id).update_all(film_id: @into.id)
    end
  end
end
