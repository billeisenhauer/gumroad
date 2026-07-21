# frozen_string_literal: true

require "spec_helper"
require "shared_examples/authorized_oauth_v1_api_method"

describe Api::V2::WorkflowsController do
  before do
    @user = create(:user)
    @app = create(:oauth_application, owner: create(:user))
  end

  def create_access_token(scopes)
    create("doorkeeper/access_token", application: @app, resource_owner_id: @user.id, scopes:)
  end

  describe "GET 'index'" do
    before do
      @action = :index
      @params = {}
    end

    it_behaves_like "authorized oauth v1 api method"
    it_behaves_like "authorized oauth v1 api method only for edit_emails scope"

    describe "when logged in with edit_emails scope" do
      before do
        @token = create_access_token("edit_emails")
        @params.merge!(access_token: @token.token)
      end

      it "returns the seller's alive workflows, newest first" do
        older = create(:audience_workflow, seller: @user, created_at: 2.minutes.ago)
        newer = create(:workflow, seller: @user, created_at: 1.minute.ago)
        create(:audience_workflow, seller: @user, deleted_at: Time.current)
        create(:audience_workflow, seller: create(:user))

        get @action, params: @params

        expect(response.parsed_body["success"]).to eq(true)
        expect(response.parsed_body["workflows"].map { _1["id"] })
          .to eq([newer, older].map(&:external_id))
      end

      it "returns nested installments with engagement metrics" do
        workflow = create(:audience_workflow, seller: @user, published_at: Time.current, first_published_at: Time.current)
        installment = create(:workflow_installment, workflow:, seller: @user, link: nil, name: "Welcome")
        CreatorEmailOpenEvent.create!(installment_id: installment.id)
        CreatorEmailClickSummary.create!(installment_id: installment.id, total_unique_clicks: 2, urls: {})
        installment.increment_total_delivered(by: 4)

        get @action, params: @params

        serialized_workflow = response.parsed_body["workflows"].sole
        expect(serialized_workflow).to include(
          "id" => workflow.external_id,
          "published" => true
        )
        expect(serialized_workflow["installments"].sole).to eq(
          "id" => installment.external_id,
          "message" => anything,
            "subject" => "Welcome",
          "delay" => { "time_duration" => 0, "time_period" => "hour" },
          "published" => true,
          "published_at" => installment.reload.published_at.as_json,
          "sent_count" => 4,
          "open_count" => 1,
          "open_rate" => 25.0,
          "click_count" => 2,
          "click_rate" => 50.0
        )
      end

      it "orders installments by delivery delay and excludes deleted ones" do
        workflow = create(:audience_workflow, seller: @user)
        later = create(:workflow_installment, workflow:, seller: @user, link: nil)
        later.installment_rule.update!(delayed_delivery_time: 1.day, time_period: InstallmentRule::DAY)
        immediate = create(:workflow_installment, workflow:, seller: @user, link: nil)
        create(:workflow_installment, workflow:, seller: @user, link: nil, deleted_at: Time.current)

        get @action, params: @params

        installments = response.parsed_body["workflows"].sole["installments"]
        expect(installments.map { _1["id"] }).to eq([immediate, later].map(&:external_id))
        expect(installments.last["delay"]).to eq("time_duration" => 1, "time_period" => "day")
      end

      it "returns an empty list for another seller's workflows" do
        create(:audience_workflow, seller: create(:user))

        get @action, params: @params

        expect(response.parsed_body).to eq({
          success: true,
          workflows: []
        }.as_json)
      end
    end

    it "grants access with the account scope" do
      token = create_access_token("account")
      get @action, params: @params.merge(access_token: token.token)
      expect(response).to be_successful
    end
  end

  describe "GET 'show'" do
    before do
      @workflow = create(:workflow, seller: @user)
      @action = :show
      @params = { id: @workflow.external_id }
    end

    it_behaves_like "authorized oauth v1 api method"
    it_behaves_like "authorized oauth v1 api method only for edit_emails scope"

    describe "when logged in with edit_emails scope" do
      before do
        @token = create_access_token("edit_emails")
        @params.merge!(access_token: @token.token)
      end

      it "returns the workflow" do
        @workflow.reload

        get @action, params: @params

        expect(response.parsed_body).to eq({
          success: true,
          workflow: {
            id: @workflow.external_id,
            name: @workflow.name,
            workflow_type: Workflow::PRODUCT_TYPE,
            workflow_trigger: nil,
            published: false,
            first_published_at: nil,
            send_to_past_customers: false,
            created_at: @workflow.created_at,
            installments: [],
            product_id: @workflow.link.external_id
          }
        }.as_json)
      end

      it "returns product and variant identifiers for a variant workflow" do
        product = create(:product, user: @user)
        variant = create(:variant, variant_category: create(:variant_category, link: product))
        workflow = create(:variant_workflow, seller: @user, link: product, base_variant: variant)

        get @action, params: @params.merge(id: workflow.external_id)

        expect(response.parsed_body["workflow"]).to include(
          "product_id" => product.external_id,
          "variant_id" => variant.external_id
        )
      end

      it "does not return another seller's workflow" do
        other_workflow = create(:audience_workflow, seller: create(:user))

        get @action, params: @params.merge(id: other_workflow.external_id)

        expect(response.parsed_body).to eq({
          success: false,
          message: "The workflow was not found."
        }.as_json)
      end

      it "does not return a deleted workflow" do
        @workflow.mark_deleted!

        get @action, params: @params

        expect(response.parsed_body).to eq({
          success: false,
          message: "The workflow was not found."
        }.as_json)
      end

      it "fails gracefully on an unknown id" do
        get @action, params: @params.merge(id: "#{@workflow.external_id}++")

        expect(response.parsed_body).to eq({
          success: false,
          message: "The workflow was not found."
        }.as_json)
      end
    end

    it "grants access with the account scope" do
      token = create_access_token("account")
      get @action, params: @params.merge(access_token: token.token)
      expect(response).to be_successful
    end
  end
end
