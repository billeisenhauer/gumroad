# frozen_string_literal: true

class Api::V2::WorkflowsController < Api::V2::BaseController
  before_action { doorkeeper_authorize! :edit_emails }
  before_action :fetch_workflow, only: %i[show]

  def index
    workflows = workflows_scope.order(created_at: :desc, id: :desc)
    success_with_object(:workflows, workflows.map { workflow_json(_1) })
  end

  def show
    success_with_object(:workflow, workflow_json(@workflow))
  end

  private
    def current_seller
      current_resource_owner
    end

    def workflows_scope
      current_seller.workflows.alive
    end

    def fetch_workflow
      @workflow = workflows_scope.find_by_external_id(params[:id])
      error_with_object(:workflow, nil) if @workflow.nil?
    end

    def workflow_json(workflow)
      json = {
        id: workflow.external_id,
        name: workflow.name,
        workflow_type: workflow.workflow_type,
        workflow_trigger: workflow.workflow_trigger,
        published: workflow.published_at.present?,
        first_published_at: workflow.first_published_at,
        send_to_past_customers: workflow.send_to_past_customers?,
        created_at: workflow.created_at,
        installments: workflow_installments(workflow).map { installment_json(_1) },
      }
      json[:product_id] = workflow.link&.external_id if workflow.product_or_variant_type?
      json[:variant_id] = workflow.base_variant&.external_id if workflow.variant_type?
      json
    end

    def workflow_installments(workflow)
      workflow.installments.alive.includes(:installment_rule).joins(:installment_rule).order("delayed_delivery_time ASC")
    end

    def installment_json(installment)
      rule = installment.installment_rule
      {
        id: installment.external_id,
        subject: installment.name,
        message: installment.message,
        delay: {
          time_duration: rule.displayable_time_duration,
          time_period: rule.time_period,
        },
        published: installment.published?,
        published_at: installment.published_at,
        sent_count: installment.customer_count,
        open_count: installment.unique_open_count,
        open_rate: installment.open_rate_percent&.round(1),
        click_count: installment.unique_click_count,
        click_rate: installment.click_rate_percent&.round(1),
      }
    end
end
