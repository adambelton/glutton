module Shared
  class FilmActionConfirmationDialog < Shared::Base
    def view_template
      tag(:dialog, id: "film-action-confirmation", class: "ui-card ui-confirmation-dialog",
        aria: { labelledby: "film-action-confirmation-title", describedby: "film-action-confirmation-film" },
        data: { controller: "film-action-confirmation",
                action: "click@document->film-action-confirmation#preview click->film-action-confirmation#stopPropagation " \
                        "close->film-action-confirmation#reset turbo:before-cache@document->film-action-confirmation#close" }) do
        h2(id: "film-action-confirmation-title", data: { film_action_confirmation_target: "title" })
        p(id: "film-action-confirmation-film", data: { film_action_confirmation_target: "film" })
        render ActionRow.new do
          render GhostButton.new(class: "ui-action-button", autofocus: true,
            data: { action: "film-action-confirmation#close" }) { t("ui.film_confirmation.cancel") }
          render PrimaryButton.new(class: "ui-action-button",
            data: { action: "film-action-confirmation#confirm" }) { t("ui.film_confirmation.confirm") }
        end
      end
    end
  end
end
