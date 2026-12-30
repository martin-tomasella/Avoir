export type Json =
  | string
  | number
  | boolean
  | null
  | { [key: string]: Json | undefined }
  | Json[]

export type Database = {
  // Allows to automatically instantiate createClient with right options
  // instead of createClient<Database, { PostgrestVersion: 'XX' }>(URL, KEY)
  __InternalSupabase: {
    PostgrestVersion: "14.4"
  }
  public: {
    Tables: {
      alarm: {
        Row: {
          asset_id: string | null
          assigned_at: string | null
          closed_at: string | null
          company_id: string
          created_at: string
          description: string | null
          device_id: string | null
          event_id: number | null
          event_ts: string
          hits: number
          id: string
          last_event_ts: string | null
          operator_id: string | null
          status: Database["public"]["Enums"]["alarm_status"]
          type: string
        }
        ComputedFields: never
        Insert: {
          asset_id?: string | null
          assigned_at?: string | null
          closed_at?: string | null
          company_id: string
          created_at?: string
          description?: string | null
          device_id?: string | null
          event_id?: number | null
          event_ts?: string
          hits?: number
          id?: string
          last_event_ts?: string | null
          operator_id?: string | null
          status?: Database["public"]["Enums"]["alarm_status"]
          type: string
        }
        Update: {
          asset_id?: string | null
          assigned_at?: string | null
          closed_at?: string | null
          company_id?: string
          created_at?: string
          description?: string | null
          device_id?: string | null
          event_id?: number | null
          event_ts?: string
          hits?: number
          id?: string
          last_event_ts?: string | null
          operator_id?: string | null
          status?: Database["public"]["Enums"]["alarm_status"]
          type?: string
        }
        Relationships: [
          {
            foreignKeyName: "alarm_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "alarm_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset_live"
            referencedColumns: ["asset_id"]
          },
          {
            foreignKeyName: "alarm_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "alarm_device_id_fkey"
            columns: ["device_id"]
            isOneToOne: false
            referencedRelation: "device"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "alarm_operator_id_fkey"
            columns: ["operator_id"]
            isOneToOne: false
            referencedRelation: "app_user"
            referencedColumns: ["id"]
          },
        ]
      }
      api_key: {
        Row: {
          company_id: string
          created_at: string
          created_by: string | null
          id: string
          key_hash: string
          last_used_at: string | null
          name: string
          prefix: string
          revoked_at: string | null
          window_count: number
          window_start: string
        }
        ComputedFields: never
        Insert: {
          company_id: string
          created_at?: string
          created_by?: string | null
          id?: string
          key_hash: string
          last_used_at?: string | null
          name: string
          prefix: string
          revoked_at?: string | null
          window_count?: number
          window_start?: string
        }
        Update: {
          company_id?: string
          created_at?: string
          created_by?: string | null
          id?: string
          key_hash?: string
          last_used_at?: string | null
          name?: string
          prefix?: string
          revoked_at?: string | null
          window_count?: number
          window_start?: string
        }
        Relationships: [
          {
            foreignKeyName: "api_key_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
        ]
      }
      app_user: {
        Row: {
          active: boolean
          company_id: string | null
          created_at: string
          email: string | null
          full_name: string | null
          id: string
          role: Database["public"]["Enums"]["user_role"]
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          company_id?: string | null
          created_at?: string
          email?: string | null
          full_name?: string | null
          id: string
          role?: Database["public"]["Enums"]["user_role"]
        }
        Update: {
          active?: boolean
          company_id?: string | null
          created_at?: string
          email?: string | null
          full_name?: string | null
          id?: string
          role?: Database["public"]["Enums"]["user_role"]
        }
        Relationships: [
          {
            foreignKeyName: "app_user_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
        ]
      }
      asset: {
        Row: {
          active: boolean
          alias: string | null
          cargo: string | null
          company_id: string
          created_at: string
          extra: NonNullable<Json>
          group_id: string | null
          id: string
          person_name: string | null
          phone: string | null
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          alias?: string | null
          cargo?: string | null
          company_id: string
          created_at?: string
          extra?: NonNullable<Json>
          group_id?: string | null
          id?: string
          person_name?: string | null
          phone?: string | null
        }
        Update: {
          active?: boolean
          alias?: string | null
          cargo?: string | null
          company_id?: string
          created_at?: string
          extra?: NonNullable<Json>
          group_id?: string | null
          id?: string
          person_name?: string | null
          phone?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "asset_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "asset_group_id_fkey"
            columns: ["group_id"]
            isOneToOne: false
            referencedRelation: "group"
            referencedColumns: ["id"]
          },
        ]
      }
      asset_schedule: {
        Row: {
          asset_id: string
          schedule_id: string
        }
        ComputedFields: never
        Insert: {
          asset_id: string
          schedule_id: string
        }
        Update: {
          asset_id?: string
          schedule_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "asset_schedule_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "asset_schedule_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset_live"
            referencedColumns: ["asset_id"]
          },
          {
            foreignKeyName: "asset_schedule_schedule_id_fkey"
            columns: ["schedule_id"]
            isOneToOne: false
            referencedRelation: "work_schedule"
            referencedColumns: ["id"]
          },
        ]
      }
      ble_sighting: {
        Row: {
          company_id: string
          geom: unknown
          id: number
          rssi: number | null
          seen_by: string | null
          tag_id: string
          ts: string
        }
        ComputedFields: never
        Insert: {
          company_id: string
          geom?: unknown
          id?: never
          rssi?: number | null
          seen_by?: string | null
          tag_id: string
          ts: string
        }
        Update: {
          company_id?: string
          geom?: unknown
          id?: never
          rssi?: number | null
          seen_by?: string | null
          tag_id?: string
          ts?: string
        }
        Relationships: [
          {
            foreignKeyName: "ble_sighting_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "ble_sighting_seen_by_fkey"
            columns: ["seen_by"]
            isOneToOne: false
            referencedRelation: "asset"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "ble_sighting_seen_by_fkey"
            columns: ["seen_by"]
            isOneToOne: false
            referencedRelation: "asset_live"
            referencedColumns: ["asset_id"]
          },
          {
            foreignKeyName: "ble_sighting_tag_id_fkey"
            columns: ["tag_id"]
            isOneToOne: false
            referencedRelation: "ble_tag"
            referencedColumns: ["id"]
          },
        ]
      }
      ble_tag: {
        Row: {
          alert_after_days: number
          company_id: string
          created_at: string
          critical: boolean
          id: string
          last_geom: unknown
          last_seen_at: string | null
          last_seen_by: string | null
          name: string
          uid: string
        }
        ComputedFields: never
        Insert: {
          alert_after_days?: number
          company_id: string
          created_at?: string
          critical?: boolean
          id?: string
          last_geom?: unknown
          last_seen_at?: string | null
          last_seen_by?: string | null
          name: string
          uid: string
        }
        Update: {
          alert_after_days?: number
          company_id?: string
          created_at?: string
          critical?: boolean
          id?: string
          last_geom?: unknown
          last_seen_at?: string | null
          last_seen_by?: string | null
          name?: string
          uid?: string
        }
        Relationships: [
          {
            foreignKeyName: "ble_tag_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "ble_tag_last_seen_by_fkey"
            columns: ["last_seen_by"]
            isOneToOne: false
            referencedRelation: "asset"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "ble_tag_last_seen_by_fkey"
            columns: ["last_seen_by"]
            isOneToOne: false
            referencedRelation: "asset_live"
            referencedColumns: ["asset_id"]
          },
        ]
      }
      client: {
        Row: {
          active: boolean
          address: string | null
          company_id: string
          contact: string | null
          control_point_id: string | null
          created_at: string
          email: string | null
          id: string
          name: string
          notes: string | null
          phone: string | null
          portfolio_id: string | null
          tax_id: string | null
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          address?: string | null
          company_id: string
          contact?: string | null
          control_point_id?: string | null
          created_at?: string
          email?: string | null
          id?: string
          name: string
          notes?: string | null
          phone?: string | null
          portfolio_id?: string | null
          tax_id?: string | null
        }
        Update: {
          active?: boolean
          address?: string | null
          company_id?: string
          contact?: string | null
          control_point_id?: string | null
          created_at?: string
          email?: string | null
          id?: string
          name?: string
          notes?: string | null
          phone?: string | null
          portfolio_id?: string | null
          tax_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "client_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_control_point_id_fkey"
            columns: ["control_point_id"]
            isOneToOne: false
            referencedRelation: "control_point"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_portfolio_id_fkey"
            columns: ["portfolio_id"]
            isOneToOne: false
            referencedRelation: "portfolio"
            referencedColumns: ["id"]
          },
        ]
      }
      company: {
        Row: {
          active: boolean
          country: string | null
          created_at: string
          id: string
          name: string
          settings: NonNullable<Json>
          timezone: string
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          country?: string | null
          created_at?: string
          id?: string
          name: string
          settings?: NonNullable<Json>
          timezone?: string
        }
        Update: {
          active?: boolean
          country?: string | null
          created_at?: string
          id?: string
          name?: string
          settings?: NonNullable<Json>
          timezone?: string
        }
        Relationships: []
      }
      control_point: {
        Row: {
          company_id: string
          created_at: string
          geom: unknown
          id: string
          meta: NonNullable<Json>
          name: string
          radius_m: number
          tag_uid: string | null
          type: string | null
        }
        ComputedFields: never
        Insert: {
          company_id: string
          created_at?: string
          geom: unknown
          id?: string
          meta?: NonNullable<Json>
          name: string
          radius_m?: number
          tag_uid?: string | null
          type?: string | null
        }
        Update: {
          company_id?: string
          created_at?: string
          geom?: unknown
          id?: string
          meta?: NonNullable<Json>
          name?: string
          radius_m?: number
          tag_uid?: string | null
          type?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "control_point_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
        ]
      }
      device: {
        Row: {
          active: boolean
          asset_id: string | null
          company_id: string
          created_at: string
          id: string
          identifier: string
          kind: Database["public"]["Enums"]["device_kind"]
          last_report_at: string | null
          model: string | null
          os: string | null
          protocol: string | null
          status: NonNullable<Json>
          status_at: string | null
          user_id: string | null
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          asset_id?: string | null
          company_id: string
          created_at?: string
          id?: string
          identifier: string
          kind: Database["public"]["Enums"]["device_kind"]
          last_report_at?: string | null
          model?: string | null
          os?: string | null
          protocol?: string | null
          status?: NonNullable<Json>
          status_at?: string | null
          user_id?: string | null
        }
        Update: {
          active?: boolean
          asset_id?: string | null
          company_id?: string
          created_at?: string
          id?: string
          identifier?: string
          kind?: Database["public"]["Enums"]["device_kind"]
          last_report_at?: string | null
          model?: string | null
          os?: string | null
          protocol?: string | null
          status?: NonNullable<Json>
          status_at?: string | null
          user_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "device_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "device_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset_live"
            referencedColumns: ["asset_id"]
          },
          {
            foreignKeyName: "device_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "device_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "app_user"
            referencedColumns: ["id"]
          },
        ]
      }
      event: {
        Row: {
          asset_id: string | null
          company_id: string
          created_at: string
          device_id: string | null
          geom: unknown
          id: number
          payload: NonNullable<Json>
          ts: string
          type: string
        }
        ComputedFields: never
        Insert: {
          asset_id?: string | null
          company_id: string
          created_at?: string
          device_id?: string | null
          geom?: unknown
          id?: never
          payload?: NonNullable<Json>
          ts: string
          type: string
        }
        Update: {
          asset_id?: string | null
          company_id?: string
          created_at?: string
          device_id?: string | null
          geom?: unknown
          id?: never
          payload?: NonNullable<Json>
          ts?: string
          type?: string
        }
        Relationships: [
          {
            foreignKeyName: "event_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "event_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset_live"
            referencedColumns: ["asset_id"]
          },
          {
            foreignKeyName: "event_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "event_device_id_fkey"
            columns: ["device_id"]
            isOneToOne: false
            referencedRelation: "device"
            referencedColumns: ["id"]
          },
        ]
      }
      event_review: {
        Row: {
          company_id: string
          event_id: number
          exception_id: string | null
          reviewed_at: string
          reviewed_by: string | null
          status: string
        }
        ComputedFields: never
        Insert: {
          company_id: string
          event_id: number
          exception_id?: string | null
          reviewed_at?: string
          reviewed_by?: string | null
          status: string
        }
        Update: {
          company_id?: string
          event_id?: number
          exception_id?: string | null
          reviewed_at?: string
          reviewed_by?: string | null
          status?: string
        }
        Relationships: [
          {
            foreignKeyName: "event_review_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "event_review_event_id_fkey"
            columns: ["event_id"]
            isOneToOne: true
            referencedRelation: "event"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "event_review_exception_id_fkey"
            columns: ["exception_id"]
            isOneToOne: false
            referencedRelation: "schedule_exception"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "event_review_reviewed_by_fkey"
            columns: ["reviewed_by"]
            isOneToOne: false
            referencedRelation: "app_user"
            referencedColumns: ["id"]
          },
        ]
      }
      form_submission: {
        Row: {
          asset_id: string | null
          client_id: string | null
          company_id: string
          data: NonNullable<Json>
          files: NonNullable<Json>
          geom: unknown
          hash: string | null
          id: string
          task_id: string | null
          template_id: string
          ts: string
          user_id: string | null
        }
        ComputedFields: never
        Insert: {
          asset_id?: string | null
          client_id?: string | null
          company_id: string
          data?: NonNullable<Json>
          files?: NonNullable<Json>
          geom?: unknown
          hash?: string | null
          id?: string
          task_id?: string | null
          template_id: string
          ts?: string
          user_id?: string | null
        }
        Update: {
          asset_id?: string | null
          client_id?: string | null
          company_id?: string
          data?: NonNullable<Json>
          files?: NonNullable<Json>
          geom?: unknown
          hash?: string | null
          id?: string
          task_id?: string | null
          template_id?: string
          ts?: string
          user_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "form_submission_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "form_submission_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset_live"
            referencedColumns: ["asset_id"]
          },
          {
            foreignKeyName: "form_submission_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "form_submission_task_id_fkey"
            columns: ["task_id"]
            isOneToOne: false
            referencedRelation: "task"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "form_submission_template_id_fkey"
            columns: ["template_id"]
            isOneToOne: false
            referencedRelation: "form_template"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "form_submission_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "app_user"
            referencedColumns: ["id"]
          },
        ]
      }
      form_template: {
        Row: {
          company_id: string
          created_at: string
          id: string
          name: string
          published: boolean
          schema: NonNullable<Json>
        }
        ComputedFields: never
        Insert: {
          company_id: string
          created_at?: string
          id?: string
          name: string
          published?: boolean
          schema?: NonNullable<Json>
        }
        Update: {
          company_id?: string
          created_at?: string
          id?: string
          name?: string
          published?: boolean
          schema?: NonNullable<Json>
        }
        Relationships: [
          {
            foreignKeyName: "form_template_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
        ]
      }
      geozone: {
        Row: {
          active: boolean
          company_id: string
          created_at: string
          geom: unknown
          id: string
          name: string
          rules: NonNullable<Json>
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          company_id: string
          created_at?: string
          geom: unknown
          id?: string
          name: string
          rules?: NonNullable<Json>
        }
        Update: {
          active?: boolean
          company_id?: string
          created_at?: string
          geom?: unknown
          id?: string
          name?: string
          rules?: NonNullable<Json>
        }
        Relationships: [
          {
            foreignKeyName: "geozone_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
        ]
      }
      group: {
        Row: {
          company_id: string
          created_at: string
          id: string
          name: string
        }
        ComputedFields: never
        Insert: {
          company_id: string
          created_at?: string
          id?: string
          name: string
        }
        Update: {
          company_id?: string
          created_at?: string
          id?: string
          name?: string
        }
        Relationships: [
          {
            foreignKeyName: "group_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
        ]
      }
      ingest_log: {
        Row: {
          at: string
          company_id: string
          device_id: string
          evt: number
          id: number
          pos: number
          received: number
          rejected: number
          source: string
        }
        ComputedFields: never
        Insert: {
          at?: string
          company_id: string
          device_id: string
          evt?: number
          id?: never
          pos?: number
          received?: number
          rejected?: number
          source: string
        }
        Update: {
          at?: string
          company_id?: string
          device_id?: string
          evt?: number
          id?: never
          pos?: number
          received?: number
          rejected?: number
          source?: string
        }
        Relationships: []
      }
      lone_worker_policy: {
        Row: {
          active: boolean
          asset_id: string | null
          company_id: string
          created_at: string
          days: number[]
          end_time: string
          fall_detection: boolean
          fall_sensitivity: string
          group_id: string | null
          id: string
          interval_min: number
          name: string
          start_time: string
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          asset_id?: string | null
          company_id: string
          created_at?: string
          days?: number[]
          end_time?: string
          fall_detection?: boolean
          fall_sensitivity?: string
          group_id?: string | null
          id?: string
          interval_min?: number
          name: string
          start_time?: string
        }
        Update: {
          active?: boolean
          asset_id?: string | null
          company_id?: string
          created_at?: string
          days?: number[]
          end_time?: string
          fall_detection?: boolean
          fall_sensitivity?: string
          group_id?: string | null
          id?: string
          interval_min?: number
          name?: string
          start_time?: string
        }
        Relationships: [
          {
            foreignKeyName: "lone_worker_policy_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "lone_worker_policy_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset_live"
            referencedColumns: ["asset_id"]
          },
          {
            foreignKeyName: "lone_worker_policy_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "lone_worker_policy_group_id_fkey"
            columns: ["group_id"]
            isOneToOne: false
            referencedRelation: "group"
            referencedColumns: ["id"]
          },
        ]
      }
      lone_worker_state: {
        Row: {
          asset_id: string
          company_id: string
          last_checkin_at: string
        }
        ComputedFields: never
        Insert: {
          asset_id: string
          company_id: string
          last_checkin_at: string
        }
        Update: {
          asset_id?: string
          company_id?: string
          last_checkin_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "lone_worker_state_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: true
            referencedRelation: "asset"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "lone_worker_state_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: true
            referencedRelation: "asset_live"
            referencedColumns: ["asset_id"]
          },
          {
            foreignKeyName: "lone_worker_state_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
        ]
      }
      message: {
        Row: {
          asset_id: string | null
          body: string
          company_id: string
          created_at: string
          from_user: string | null
          id: number
          read_at: string | null
        }
        ComputedFields: never
        Insert: {
          asset_id?: string | null
          body: string
          company_id: string
          created_at?: string
          from_user?: string | null
          id?: number
          read_at?: string | null
        }
        Update: {
          asset_id?: string | null
          body?: string
          company_id?: string
          created_at?: string
          from_user?: string | null
          id?: number
          read_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "message_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "message_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset_live"
            referencedColumns: ["asset_id"]
          },
          {
            foreignKeyName: "message_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "message_from_user_fkey"
            columns: ["from_user"]
            isOneToOne: false
            referencedRelation: "app_user"
            referencedColumns: ["id"]
          },
        ]
      }
      opportunity: {
        Row: {
          amount: number | null
          asset_id: string | null
          client_id: string | null
          company_id: string
          created_at: string
          expected_close: string | null
          id: string
          notes: string | null
          stage: string
          title: string
        }
        ComputedFields: never
        Insert: {
          amount?: number | null
          asset_id?: string | null
          client_id?: string | null
          company_id: string
          created_at?: string
          expected_close?: string | null
          id?: string
          notes?: string | null
          stage?: string
          title: string
        }
        Update: {
          amount?: number | null
          asset_id?: string | null
          client_id?: string | null
          company_id?: string
          created_at?: string
          expected_close?: string | null
          id?: string
          notes?: string | null
          stage?: string
          title?: string
        }
        Relationships: [
          {
            foreignKeyName: "opportunity_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "opportunity_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset_live"
            referencedColumns: ["asset_id"]
          },
          {
            foreignKeyName: "opportunity_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "client"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "opportunity_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
        ]
      }
      patrol: {
        Row: {
          active: boolean
          asset_id: string | null
          company_id: string
          created_at: string
          days: number[]
          end_time: string
          frequency_min: number
          group_id: string | null
          id: string
          name: string
          points: string[]
          start_time: string
          tolerance_min: number
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          asset_id?: string | null
          company_id: string
          created_at?: string
          days?: number[]
          end_time?: string
          frequency_min?: number
          group_id?: string | null
          id?: string
          name: string
          points: string[]
          start_time?: string
          tolerance_min?: number
        }
        Update: {
          active?: boolean
          asset_id?: string | null
          company_id?: string
          created_at?: string
          days?: number[]
          end_time?: string
          frequency_min?: number
          group_id?: string | null
          id?: string
          name?: string
          points?: string[]
          start_time?: string
          tolerance_min?: number
        }
        Relationships: [
          {
            foreignKeyName: "patrol_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "patrol_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset_live"
            referencedColumns: ["asset_id"]
          },
          {
            foreignKeyName: "patrol_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "patrol_group_id_fkey"
            columns: ["group_id"]
            isOneToOne: false
            referencedRelation: "group"
            referencedColumns: ["id"]
          },
        ]
      }
      patrol_check: {
        Row: {
          company_id: string
          control_point_id: string
          distance_m: number | null
          geom: unknown
          id: number
          method: string
          note: string | null
          photo: string | null
          run_id: string
          ts: string
        }
        ComputedFields: never
        Insert: {
          company_id: string
          control_point_id: string
          distance_m?: number | null
          geom?: unknown
          id?: never
          method: string
          note?: string | null
          photo?: string | null
          run_id: string
          ts?: string
        }
        Update: {
          company_id?: string
          control_point_id?: string
          distance_m?: number | null
          geom?: unknown
          id?: never
          method?: string
          note?: string | null
          photo?: string | null
          run_id?: string
          ts?: string
        }
        Relationships: [
          {
            foreignKeyName: "patrol_check_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "patrol_check_control_point_id_fkey"
            columns: ["control_point_id"]
            isOneToOne: false
            referencedRelation: "control_point"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "patrol_check_run_id_fkey"
            columns: ["run_id"]
            isOneToOne: false
            referencedRelation: "patrol_run"
            referencedColumns: ["id"]
          },
        ]
      }
      patrol_run: {
        Row: {
          asset_id: string | null
          company_id: string
          finished_at: string | null
          id: string
          patrol_id: string
          started_at: string
          status: string
        }
        ComputedFields: never
        Insert: {
          asset_id?: string | null
          company_id: string
          finished_at?: string | null
          id?: string
          patrol_id: string
          started_at?: string
          status?: string
        }
        Update: {
          asset_id?: string | null
          company_id?: string
          finished_at?: string | null
          id?: string
          patrol_id?: string
          started_at?: string
          status?: string
        }
        Relationships: [
          {
            foreignKeyName: "patrol_run_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "patrol_run_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset_live"
            referencedColumns: ["asset_id"]
          },
          {
            foreignKeyName: "patrol_run_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "patrol_run_patrol_id_fkey"
            columns: ["patrol_id"]
            isOneToOne: false
            referencedRelation: "patrol"
            referencedColumns: ["id"]
          },
        ]
      }
      portfolio: {
        Row: {
          asset_id: string | null
          company_id: string
          created_at: string
          id: string
          name: string
        }
        ComputedFields: never
        Insert: {
          asset_id?: string | null
          company_id: string
          created_at?: string
          id?: string
          name: string
        }
        Update: {
          asset_id?: string | null
          company_id?: string
          created_at?: string
          id?: string
          name?: string
        }
        Relationships: [
          {
            foreignKeyName: "portfolio_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "portfolio_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset_live"
            referencedColumns: ["asset_id"]
          },
          {
            foreignKeyName: "portfolio_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
        ]
      }
      position: {
        Row: {
          altitude: number | null
          asset_id: string | null
          attributes: NonNullable<Json>
          company_id: string
          created_at: string
          device_id: string
          geom: unknown
          heading: number | null
          id: number
          satellites: number | null
          speed: number | null
          ts: string
        }
        ComputedFields: never
        Insert: {
          altitude?: number | null
          asset_id?: string | null
          attributes?: NonNullable<Json>
          company_id: string
          created_at?: string
          device_id: string
          geom: unknown
          heading?: number | null
          id?: never
          satellites?: number | null
          speed?: number | null
          ts: string
        }
        Update: {
          altitude?: number | null
          asset_id?: string | null
          attributes?: NonNullable<Json>
          company_id?: string
          created_at?: string
          device_id?: string
          geom?: unknown
          heading?: number | null
          id?: never
          satellites?: number | null
          speed?: number | null
          ts?: string
        }
        Relationships: [
          {
            foreignKeyName: "position_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "position_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset_live"
            referencedColumns: ["asset_id"]
          },
          {
            foreignKeyName: "position_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "position_device_id_fkey"
            columns: ["device_id"]
            isOneToOne: false
            referencedRelation: "device"
            referencedColumns: ["id"]
          },
        ]
      }
      product: {
        Row: {
          active: boolean
          company_id: string
          created_at: string
          id: string
          name: string
          price: number
          sku: string | null
          stock: number
          unit: string
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          company_id: string
          created_at?: string
          id?: string
          name: string
          price?: number
          sku?: string | null
          stock?: number
          unit?: string
        }
        Update: {
          active?: boolean
          company_id?: string
          created_at?: string
          id?: string
          name?: string
          price?: number
          sku?: string | null
          stock?: number
          unit?: string
        }
        Relationships: [
          {
            foreignKeyName: "product_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
        ]
      }
      report_run: {
        Row: {
          company_id: string
          created_at: string
          error: string | null
          file_path: string | null
          id: string
          kind: string
          period_from: string
          period_to: string
          rows: number | null
          schedule_id: string | null
          status: string
        }
        ComputedFields: never
        Insert: {
          company_id: string
          created_at?: string
          error?: string | null
          file_path?: string | null
          id?: string
          kind: string
          period_from: string
          period_to: string
          rows?: number | null
          schedule_id?: string | null
          status?: string
        }
        Update: {
          company_id?: string
          created_at?: string
          error?: string | null
          file_path?: string | null
          id?: string
          kind?: string
          period_from?: string
          period_to?: string
          rows?: number | null
          schedule_id?: string | null
          status?: string
        }
        Relationships: [
          {
            foreignKeyName: "report_run_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "report_run_schedule_id_fkey"
            columns: ["schedule_id"]
            isOneToOne: false
            referencedRelation: "report_schedule"
            referencedColumns: ["id"]
          },
        ]
      }
      report_schedule: {
        Row: {
          active: boolean
          company_id: string
          created_at: string
          frequency: string
          hour: number
          id: string
          kind: string
          last_run_at: string | null
          monthday: number
          name: string
          recipients: string[]
          weekday: number
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          company_id: string
          created_at?: string
          frequency: string
          hour?: number
          id?: string
          kind: string
          last_run_at?: string | null
          monthday?: number
          name: string
          recipients: string[]
          weekday?: number
        }
        Update: {
          active?: boolean
          company_id?: string
          created_at?: string
          frequency?: string
          hour?: number
          id?: string
          kind?: string
          last_run_at?: string | null
          monthday?: number
          name?: string
          recipients?: string[]
          weekday?: number
        }
        Relationships: [
          {
            foreignKeyName: "report_schedule_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
        ]
      }
      route_plan: {
        Row: {
          asset_id: string
          company_id: string
          created_at: string
          day: string
          id: string
          km: number | null
          minutes: number | null
          polyline: string | null
          published_at: string | null
        }
        ComputedFields: never
        Insert: {
          asset_id: string
          company_id: string
          created_at?: string
          day: string
          id?: string
          km?: number | null
          minutes?: number | null
          polyline?: string | null
          published_at?: string | null
        }
        Update: {
          asset_id?: string
          company_id?: string
          created_at?: string
          day?: string
          id?: string
          km?: number | null
          minutes?: number | null
          polyline?: string | null
          published_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "route_plan_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "route_plan_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset_live"
            referencedColumns: ["asset_id"]
          },
          {
            foreignKeyName: "route_plan_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
        ]
      }
      sales_order: {
        Row: {
          asset_id: string | null
          client_id: string | null
          company_id: string
          created_at: string
          id: string
          notes: string | null
          status: string
        }
        ComputedFields: never
        Insert: {
          asset_id?: string | null
          client_id?: string | null
          company_id: string
          created_at?: string
          id?: string
          notes?: string | null
          status?: string
        }
        Update: {
          asset_id?: string | null
          client_id?: string | null
          company_id?: string
          created_at?: string
          id?: string
          notes?: string | null
          status?: string
        }
        Relationships: [
          {
            foreignKeyName: "sales_order_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "sales_order_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset_live"
            referencedColumns: ["asset_id"]
          },
          {
            foreignKeyName: "sales_order_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "client"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "sales_order_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
        ]
      }
      sales_order_item: {
        Row: {
          company_id: string
          id: string
          order_id: string
          price: number
          product_id: string | null
          qty: number
        }
        ComputedFields: never
        Insert: {
          company_id: string
          id?: string
          order_id: string
          price: number
          product_id?: string | null
          qty: number
        }
        Update: {
          company_id?: string
          id?: string
          order_id?: string
          price?: number
          product_id?: string | null
          qty?: number
        }
        Relationships: [
          {
            foreignKeyName: "sales_order_item_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "sales_order_item_order_id_fkey"
            columns: ["order_id"]
            isOneToOne: false
            referencedRelation: "sales_order"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "sales_order_item_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "product"
            referencedColumns: ["id"]
          },
        ]
      }
      schedule_exception: {
        Row: {
          asset_id: string | null
          company_id: string
          created_at: string
          created_by: string | null
          ends_at: string
          id: string
          kind: string
          note: string | null
          starts_at: string
        }
        ComputedFields: never
        Insert: {
          asset_id?: string | null
          company_id: string
          created_at?: string
          created_by?: string | null
          ends_at: string
          id?: string
          kind: string
          note?: string | null
          starts_at: string
        }
        Update: {
          asset_id?: string | null
          company_id?: string
          created_at?: string
          created_by?: string | null
          ends_at?: string
          id?: string
          kind?: string
          note?: string | null
          starts_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "schedule_exception_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "schedule_exception_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset_live"
            referencedColumns: ["asset_id"]
          },
          {
            foreignKeyName: "schedule_exception_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "schedule_exception_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "app_user"
            referencedColumns: ["id"]
          },
        ]
      }
      share_link: {
        Row: {
          company_id: string
          created_at: string
          expires_at: string
          id: string
          revoked_at: string | null
          token: string
          visit_id: string
        }
        ComputedFields: never
        Insert: {
          company_id: string
          created_at?: string
          expires_at?: string
          id?: string
          revoked_at?: string | null
          token?: string
          visit_id: string
        }
        Update: {
          company_id?: string
          created_at?: string
          expires_at?: string
          id?: string
          revoked_at?: string | null
          token?: string
          visit_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "share_link_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "share_link_visit_id_fkey"
            columns: ["visit_id"]
            isOneToOne: false
            referencedRelation: "visit"
            referencedColumns: ["id"]
          },
        ]
      }
      spatial_ref_sys: {
        Row: {
          auth_name: string | null
          auth_srid: number | null
          proj4text: string | null
          srid: number
          srtext: string | null
        }
        ComputedFields: never
        Insert: {
          auth_name?: string | null
          auth_srid?: number | null
          proj4text?: string | null
          srid: number
          srtext?: string | null
        }
        Update: {
          auth_name?: string | null
          auth_srid?: number | null
          proj4text?: string | null
          srid?: number
          srtext?: string | null
        }
        Relationships: []
      }
      task: {
        Row: {
          asset_id: string | null
          company_id: string
          control_point_id: string | null
          created_at: string
          description: string | null
          finished_at: string | null
          form_template_id: string | null
          geofence: NonNullable<Json>
          id: string
          notes: string | null
          number: number
          priority: string
          scheduled_at: string | null
          started_at: string | null
          status: Database["public"]["Enums"]["task_status"]
          title: string | null
          type: string | null
          type_id: string | null
        }
        ComputedFields: never
        Insert: {
          asset_id?: string | null
          company_id: string
          control_point_id?: string | null
          created_at?: string
          description?: string | null
          finished_at?: string | null
          form_template_id?: string | null
          geofence?: NonNullable<Json>
          id?: string
          notes?: string | null
          number?: number
          priority?: string
          scheduled_at?: string | null
          started_at?: string | null
          status?: Database["public"]["Enums"]["task_status"]
          title?: string | null
          type?: string | null
          type_id?: string | null
        }
        Update: {
          asset_id?: string | null
          company_id?: string
          control_point_id?: string | null
          created_at?: string
          description?: string | null
          finished_at?: string | null
          form_template_id?: string | null
          geofence?: NonNullable<Json>
          id?: string
          notes?: string | null
          number?: number
          priority?: string
          scheduled_at?: string | null
          started_at?: string | null
          status?: Database["public"]["Enums"]["task_status"]
          title?: string | null
          type?: string | null
          type_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "task_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "task_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset_live"
            referencedColumns: ["asset_id"]
          },
          {
            foreignKeyName: "task_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "task_control_point_id_fkey"
            columns: ["control_point_id"]
            isOneToOne: false
            referencedRelation: "control_point"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "task_form_template_id_fkey"
            columns: ["form_template_id"]
            isOneToOne: false
            referencedRelation: "form_template"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "task_type_id_fkey"
            columns: ["type_id"]
            isOneToOne: false
            referencedRelation: "task_type"
            referencedColumns: ["id"]
          },
        ]
      }
      task_type: {
        Row: {
          color: string
          company_id: string
          created_at: string
          form_template_id: string | null
          icon: string
          id: string
          name: string
        }
        ComputedFields: never
        Insert: {
          color?: string
          company_id: string
          created_at?: string
          form_template_id?: string | null
          icon?: string
          id?: string
          name: string
        }
        Update: {
          color?: string
          company_id?: string
          created_at?: string
          form_template_id?: string | null
          icon?: string
          id?: string
          name?: string
        }
        Relationships: [
          {
            foreignKeyName: "task_type_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "task_type_form_template_id_fkey"
            columns: ["form_template_id"]
            isOneToOne: false
            referencedRelation: "form_template"
            referencedColumns: ["id"]
          },
        ]
      }
      user_group: {
        Row: {
          group_id: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          group_id: string
          user_id: string
        }
        Update: {
          group_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "user_group_group_id_fkey"
            columns: ["group_id"]
            isOneToOne: false
            referencedRelation: "group"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "user_group_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "app_user"
            referencedColumns: ["id"]
          },
        ]
      }
      visit: {
        Row: {
          asset_id: string | null
          checkin_at: string | null
          checkout_at: string | null
          client_id: string | null
          company_id: string
          created_at: string
          eta: string | null
          id: string
          notes: string | null
          route_order: number | null
          route_plan_id: string | null
          scheduled_at: string
          status: string
        }
        ComputedFields: never
        Insert: {
          asset_id?: string | null
          checkin_at?: string | null
          checkout_at?: string | null
          client_id?: string | null
          company_id: string
          created_at?: string
          eta?: string | null
          id?: string
          notes?: string | null
          route_order?: number | null
          route_plan_id?: string | null
          scheduled_at: string
          status?: string
        }
        Update: {
          asset_id?: string | null
          checkin_at?: string | null
          checkout_at?: string | null
          client_id?: string | null
          company_id?: string
          created_at?: string
          eta?: string | null
          id?: string
          notes?: string | null
          route_order?: number | null
          route_plan_id?: string | null
          scheduled_at?: string
          status?: string
        }
        Relationships: [
          {
            foreignKeyName: "visit_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "visit_asset_id_fkey"
            columns: ["asset_id"]
            isOneToOne: false
            referencedRelation: "asset_live"
            referencedColumns: ["asset_id"]
          },
          {
            foreignKeyName: "visit_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "client"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "visit_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "visit_route_plan_id_fkey"
            columns: ["route_plan_id"]
            isOneToOne: false
            referencedRelation: "route_plan"
            referencedColumns: ["id"]
          },
        ]
      }
      webhook_delivery: {
        Row: {
          attempt: number
          company_id: string
          created_at: string
          event: string
          id: number
          next_attempt_at: string
          payload: NonNullable<Json>
          response_body: string | null
          response_code: number | null
          sent_at: string | null
          status: string
          subscription_id: string
        }
        ComputedFields: never
        Insert: {
          attempt?: number
          company_id: string
          created_at?: string
          event: string
          id?: never
          next_attempt_at?: string
          payload: NonNullable<Json>
          response_body?: string | null
          response_code?: number | null
          sent_at?: string | null
          status?: string
          subscription_id: string
        }
        Update: {
          attempt?: number
          company_id?: string
          created_at?: string
          event?: string
          id?: never
          next_attempt_at?: string
          payload?: NonNullable<Json>
          response_body?: string | null
          response_code?: number | null
          sent_at?: string | null
          status?: string
          subscription_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "webhook_delivery_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "webhook_delivery_subscription_id_fkey"
            columns: ["subscription_id"]
            isOneToOne: false
            referencedRelation: "webhook_subscription"
            referencedColumns: ["id"]
          },
        ]
      }
      webhook_subscription: {
        Row: {
          active: boolean
          company_id: string
          created_at: string
          events: string[]
          id: string
          secret: string
          url: string
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          company_id: string
          created_at?: string
          events: string[]
          id?: string
          secret?: string
          url: string
        }
        Update: {
          active?: boolean
          company_id?: string
          created_at?: string
          events?: string[]
          id?: string
          secret?: string
          url?: string
        }
        Relationships: [
          {
            foreignKeyName: "webhook_subscription_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
        ]
      }
      work_schedule: {
        Row: {
          auto_end: boolean
          company_id: string
          created_at: string
          id: string
          late_alert_min: number | null
          name: string
          rules: NonNullable<Json>
        }
        ComputedFields: never
        Insert: {
          auto_end?: boolean
          company_id: string
          created_at?: string
          id?: string
          late_alert_min?: number | null
          name: string
          rules?: NonNullable<Json>
        }
        Update: {
          auto_end?: boolean
          company_id?: string
          created_at?: string
          id?: string
          late_alert_min?: number | null
          name?: string
          rules?: NonNullable<Json>
        }
        Relationships: [
          {
            foreignKeyName: "work_schedule_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
        ]
      }
    }
    Views: {
      asset_live: {
        Row: {
          alias: string | null
          asset_id: string | null
          attributes: Json | null
          cargo: string | null
          company_id: string | null
          group_id: string | null
          group_name: string | null
          lat: number | null
          lon: number | null
          person_name: string | null
          speed: number | null
          ts: string | null
        }
        ComputedFields: never
        Relationships: [
          {
            foreignKeyName: "asset_company_id_fkey"
            columns: ["company_id"]
            isOneToOne: false
            referencedRelation: "company"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "asset_group_id_fkey"
            columns: ["group_id"]
            isOneToOne: false
            referencedRelation: "group"
            referencedColumns: ["id"]
          },
        ]
      }
      geography_columns: {
        Row: {
          coord_dimension: number | null
          f_geography_column: unknown
          f_table_catalog: unknown
          f_table_name: unknown
          f_table_schema: unknown
          srid: number | null
          type: string | null
        }
        ComputedFields: never
        Relationships: []
      }
      geometry_columns: {
        Row: {
          coord_dimension: number | null
          f_geometry_column: unknown
          f_table_catalog: string | null
          f_table_name: unknown
          f_table_schema: unknown
          srid: number | null
          type: string | null
        }
        ComputedFields: never
        Insert: {
          coord_dimension?: number | null
          f_geometry_column?: unknown
          f_table_catalog?: string | null
          f_table_name?: unknown
          f_table_schema?: unknown
          srid?: number | null
          type?: string | null
        }
        Update: {
          coord_dimension?: number | null
          f_geometry_column?: unknown
          f_table_catalog?: string | null
          f_table_name?: unknown
          f_table_schema?: unknown
          srid?: number | null
          type?: string | null
        }
        Relationships: []
      }
    }
    Functions: {
      _postgis_deprecate: {
        Args: { newname: string; oldname: string; version: string }
        Returns: undefined
      }
      _postgis_index_extent: {
        Args: { col: string; tbl: unknown }
        Returns: unknown
      }
      _postgis_pgsql_version: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      _postgis_scripts_pgsql_version: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      _postgis_selectivity: {
        Args: { att_name: string; geom: unknown; mode?: string; tbl: unknown }
        Returns: number
      }
      _postgis_stats: {
        Args: { ""?: string; att_name: string; tbl: unknown }
        Returns: string
      }
      _st_3dintersects: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      _st_contains: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      _st_containsproperly: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      _st_coveredby:
        | { Args: { geog1: unknown; geog2: unknown }; Returns: boolean }
        | { Args: { geom1: unknown; geom2: unknown }; Returns: boolean }
      _st_covers:
        | { Args: { geog1: unknown; geog2: unknown }; Returns: boolean }
        | { Args: { geom1: unknown; geom2: unknown }; Returns: boolean }
      _st_crosses: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      _st_dwithin: {
        Args: {
          geog1: unknown
          geog2: unknown
          tolerance: number
          use_spheroid?: boolean
        }
        Returns: boolean
      }
      _st_equals: { Args: { geom1: unknown; geom2: unknown }; Returns: boolean }
      _st_intersects: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      _st_linecrossingdirection: {
        Args: { line1: unknown; line2: unknown }
        Returns: number
      }
      _st_longestline: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: unknown
      }
      _st_maxdistance: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: number
      }
      _st_orderingequals: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      _st_overlaps: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      _st_sortablehash: { Args: { geom: unknown }; Returns: number }
      _st_touches: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      _st_voronoi: {
        Args: {
          clip?: unknown
          g1: unknown
          return_polygons?: boolean
          tolerance?: number
        }
        Returns: unknown
      }
      _st_within: { Args: { geom1: unknown; geom2: unknown }; Returns: boolean }
      addauth: { Args: { "": string }; Returns: boolean }
      addgeometrycolumn:
        | {
            Args: {
              catalog_name: string
              column_name: string
              new_dim: number
              new_srid_in: number
              new_type: string
              schema_name: string
              table_name: string
              use_typmod?: boolean
            }
            Returns: string
          }
        | {
            Args: {
              column_name: string
              new_dim: number
              new_srid: number
              new_type: string
              schema_name: string
              table_name: string
              use_typmod?: boolean
            }
            Returns: string
          }
        | {
            Args: {
              column_name: string
              new_dim: number
              new_srid: number
              new_type: string
              table_name: string
              use_typmod?: boolean
            }
            Returns: string
          }
      api_alarms: {
        Args: { p_company: string; p_since: string }
        Returns: Json
      }
      api_assets: { Args: { p_company: string }; Returns: Json }
      api_auth: { Args: { p_key_hash: string }; Returns: Json }
      api_form_submissions: {
        Args: { p_company: string; p_since: string }
        Returns: Json
      }
      api_key_create: { Args: { p_name: string }; Returns: Json }
      api_key_revoke: { Args: { p_id: string }; Returns: undefined }
      api_positions_last: { Args: { p_company: string }; Returns: Json }
      api_tasks: {
        Args: { p_company: string; p_status: string }
        Returns: Json
      }
      api_visits: { Args: { p_company: string; p_day: string }; Returns: Json }
      app_ble_report: { Args: { p_rows: Json }; Returns: number }
      app_ble_tags: { Args: Record<PropertyKey, never>; Returns: Json }
      app_forms: { Args: Record<PropertyKey, never>; Returns: Json }
      app_lone_worker: { Args: Record<PropertyKey, never>; Returns: Json }
      app_lone_worker_alarm: {
        Args: {
          p_detail?: string
          p_kind: string
          p_lat?: number
          p_lon?: number
        }
        Returns: undefined
      }
      app_lone_worker_checkin: {
        Args: { p_lat?: number; p_lon?: number }
        Returns: Json
      }
      app_messages: { Args: Record<PropertyKey, never>; Returns: Json }
      app_messages_read: { Args: { p_upto: number }; Returns: Json }
      app_my_schedule: { Args: Record<PropertyKey, never>; Returns: Json }
      app_my_tasks: { Args: Record<PropertyKey, never>; Returns: Json }
      app_my_visits: { Args: Record<PropertyKey, never>; Returns: Json }
      app_patrol_check: {
        Args: {
          p_lat: number
          p_lon: number
          p_method: string
          p_note?: string
          p_photo?: string
          p_point: string
          p_run: string
          p_tag: string
        }
        Returns: Json
      }
      app_patrol_finish: { Args: { p_run: string }; Returns: Json }
      app_patrol_start: { Args: { p_patrol: string }; Returns: string }
      app_patrols: { Args: Record<PropertyKey, never>; Returns: Json }
      app_send_message: { Args: { p_body: string }; Returns: Json }
      app_submit_form: {
        Args: {
          p_client_id: string
          p_data: Json
          p_lat?: number
          p_lon?: number
          p_task?: string
          p_template: string
          p_ts: string
        }
        Returns: Json
      }
      app_task_set_status: {
        Args: {
          p_notes?: string
          p_status: string
          p_task: string
          p_ts?: string
        }
        Returns: Json
      }
      app_visit_set_status: {
        Args: { p_notes?: string; p_status: string; p_visit: string }
        Returns: Json
      }
      asset_track: {
        Args: { p_asset: string; p_from: string; p_to: string }
        Returns: {
          lat: number
          lon: number
          speed: number
          ts: string
        }[]
      }
      company_branding_set: { Args: { p_branding: Json }; Returns: undefined }
      control_points_geojson: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      current_company_id: { Args: Record<PropertyKey, never>; Returns: string }
      current_user_role: {
        Args: Record<PropertyKey, never>
        Returns: Database["public"]["Enums"]["user_role"]
      }
      disablelongtransactions: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      dropgeometrycolumn:
        | {
            Args: {
              catalog_name: string
              column_name: string
              schema_name: string
              table_name: string
            }
            Returns: string
          }
        | {
            Args: {
              column_name: string
              schema_name: string
              table_name: string
            }
            Returns: string
          }
        | { Args: { column_name: string; table_name: string }; Returns: string }
      dropgeometrytable:
        | {
            Args: {
              catalog_name: string
              schema_name: string
              table_name: string
            }
            Returns: string
          }
        | { Args: { schema_name: string; table_name: string }; Returns: string }
        | { Args: { table_name: string }; Returns: string }
      enablelongtransactions: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      equals: { Args: { geom1: unknown; geom2: unknown }; Returns: boolean }
      flota_resumen: {
        Args: { p_desde: string; p_hasta: string }
        Returns: {
          activo: string
          alarmas_abiertas: number
          asset_id: string
          eventos: Json
          km: number
          posiciones: number
          ultimo_reporte: string
          vel_max: number
          vel_prom_en_mov: number
        }[]
      }
      form_receipt: { Args: { p_id: string }; Returns: Json }
      geometry: { Args: { "": string }; Returns: unknown }
      geometry_above: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_below: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_cmp: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: number
      }
      geometry_contained_3d: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_contains: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_contains_3d: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_distance_box: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: number
      }
      geometry_distance_centroid: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: number
      }
      geometry_eq: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_ge: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_gt: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_le: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_left: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_lt: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_overabove: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_overbelow: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_overlaps: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_overlaps_3d: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_overleft: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_overright: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_right: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_same: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_same_3d: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geometry_within: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      geomfromewkt: { Args: { "": string }; Returns: unknown }
      geozones_geojson: { Args: Record<PropertyKey, never>; Returns: Json }
      gettransactionid: { Args: Record<PropertyKey, never>; Returns: unknown }
      ingest_app: { Args: { p_install: string; p_msgs: Json }; Returns: Json }
      is_super_admin: { Args: Record<PropertyKey, never>; Returns: boolean }
      longtransactionsenabled: {
        Args: Record<PropertyKey, never>
        Returns: boolean
      }
      patrol_compliance: {
        Args: { p_from: string; p_to: string }
        Returns: Json
      }
      populate_geometry_columns:
        | { Args: { tbl_oid: unknown; use_typmod?: boolean }; Returns: number }
        | { Args: { use_typmod?: boolean }; Returns: string }
      postgis_constraint_dims: {
        Args: { geomcolumn: string; geomschema: string; geomtable: string }
        Returns: number
      }
      postgis_constraint_srid: {
        Args: { geomcolumn: string; geomschema: string; geomtable: string }
        Returns: number
      }
      postgis_constraint_type: {
        Args: { geomcolumn: string; geomschema: string; geomtable: string }
        Returns: string
      }
      postgis_extensions_upgrade: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      postgis_full_version: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      postgis_geos_version: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      postgis_lib_build_date: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      postgis_lib_revision: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      postgis_lib_version: { Args: Record<PropertyKey, never>; Returns: string }
      postgis_libjson_version: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      postgis_liblwgeom_version: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      postgis_libprotobuf_version: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      postgis_libxml_version: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      postgis_proj_version: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      postgis_scripts_build_date: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      postgis_scripts_installed: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      postgis_scripts_released: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      postgis_svn_version: { Args: Record<PropertyKey, never>; Returns: string }
      postgis_type_name: {
        Args: {
          coord_dimension: number
          geomname: string
          use_new_name?: boolean
        }
        Returns: string
      }
      postgis_version: { Args: Record<PropertyKey, never>; Returns: string }
      postgis_wagyu_version: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      public_branding: { Args: { p_host: string }; Returns: Json }
      public_tracking: { Args: { p_token: string }; Returns: Json }
      register_app_device: { Args: { p_install: string }; Returns: string }
      report_due: { Args: Record<PropertyKey, never>; Returns: Json }
      report_rows: {
        Args: {
          p_company: string
          p_from: string
          p_kind: string
          p_to: string
        }
        Returns: Json
      }
      report_run_now: { Args: { p_schedule: string }; Returns: undefined }
      route_candidates: {
        Args: { p_asset: string; p_day: string }
        Returns: Json
      }
      route_plan_save: {
        Args: {
          p_asset: string
          p_day: string
          p_etas: string[]
          p_km: number
          p_minutes: number
          p_polyline: string
          p_publish: boolean
          p_visits: string[]
        }
        Returns: string
      }
      st_3dclosestpoint: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: unknown
      }
      st_3ddistance: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: number
      }
      st_3dintersects: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      st_3dlongestline: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: unknown
      }
      st_3dmakebox: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: unknown
      }
      st_3dmaxdistance: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: number
      }
      st_3dshortestline: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: unknown
      }
      st_addpoint: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: unknown
      }
      st_angle:
        | { Args: { line1: unknown; line2: unknown }; Returns: number }
        | {
            Args: { pt1: unknown; pt2: unknown; pt3: unknown; pt4?: unknown }
            Returns: number
          }
      st_area:
        | { Args: { geog: unknown; use_spheroid?: boolean }; Returns: number }
        | { Args: { "": string }; Returns: number }
      st_asencodedpolyline: {
        Args: { geom: unknown; nprecision?: number }
        Returns: string
      }
      st_asewkt: { Args: { "": string }; Returns: string }
      st_asgeojson:
        | {
            Args: { geog: unknown; maxdecimaldigits?: number; options?: number }
            Returns: string
          }
        | {
            Args: { geom: unknown; maxdecimaldigits?: number; options?: number }
            Returns: string
          }
        | {
            Args: {
              geom_column?: string
              maxdecimaldigits?: number
              pretty_bool?: boolean
              r: Record<string, unknown>
            }
            Returns: string
          }
        | { Args: { "": string }; Returns: string }
      st_asgml:
        | {
            Args: {
              geog: unknown
              id?: string
              maxdecimaldigits?: number
              nprefix?: string
              options?: number
            }
            Returns: string
          }
        | {
            Args: { geom: unknown; maxdecimaldigits?: number; options?: number }
            Returns: string
          }
        | { Args: { "": string }; Returns: string }
        | {
            Args: {
              geog: unknown
              id?: string
              maxdecimaldigits?: number
              nprefix?: string
              options?: number
              version: number
            }
            Returns: string
          }
        | {
            Args: {
              geom: unknown
              id?: string
              maxdecimaldigits?: number
              nprefix?: string
              options?: number
              version: number
            }
            Returns: string
          }
      st_askml:
        | {
            Args: { geog: unknown; maxdecimaldigits?: number; nprefix?: string }
            Returns: string
          }
        | {
            Args: { geom: unknown; maxdecimaldigits?: number; nprefix?: string }
            Returns: string
          }
        | { Args: { "": string }; Returns: string }
      st_aslatlontext: {
        Args: { geom: unknown; tmpl?: string }
        Returns: string
      }
      st_asmarc21: { Args: { format?: string; geom: unknown }; Returns: string }
      st_asmvtgeom: {
        Args: {
          bounds: unknown
          buffer?: number
          clip_geom?: boolean
          extent?: number
          geom: unknown
        }
        Returns: unknown
      }
      st_assvg:
        | {
            Args: { geog: unknown; maxdecimaldigits?: number; rel?: number }
            Returns: string
          }
        | {
            Args: { geom: unknown; maxdecimaldigits?: number; rel?: number }
            Returns: string
          }
        | { Args: { "": string }; Returns: string }
      st_astext: { Args: { "": string }; Returns: string }
      st_astwkb:
        | {
            Args: {
              geom: unknown
              prec?: number
              prec_m?: number
              prec_z?: number
              with_boxes?: boolean
              with_sizes?: boolean
            }
            Returns: string
          }
        | {
            Args: {
              geom: unknown[]
              ids: number[]
              prec?: number
              prec_m?: number
              prec_z?: number
              with_boxes?: boolean
              with_sizes?: boolean
            }
            Returns: string
          }
      st_asx3d: {
        Args: { geom: unknown; maxdecimaldigits?: number; options?: number }
        Returns: string
      }
      st_azimuth:
        | { Args: { geog1: unknown; geog2: unknown }; Returns: number }
        | { Args: { geom1: unknown; geom2: unknown }; Returns: number }
      st_boundingdiagonal: {
        Args: { fits?: boolean; geom: unknown }
        Returns: unknown
      }
      st_buffer:
        | {
            Args: { geom: unknown; options?: string; radius: number }
            Returns: unknown
          }
        | {
            Args: { geom: unknown; quadsegs: number; radius: number }
            Returns: unknown
          }
      st_centroid: { Args: { "": string }; Returns: unknown }
      st_clipbybox2d: {
        Args: { box: unknown; geom: unknown }
        Returns: unknown
      }
      st_closestpoint: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: unknown
      }
      st_collect: { Args: { geom1: unknown; geom2: unknown }; Returns: unknown }
      st_concavehull: {
        Args: {
          param_allow_holes?: boolean
          param_geom: unknown
          param_pctconvex: number
        }
        Returns: unknown
      }
      st_contains: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      st_containsproperly: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      st_coorddim: { Args: { geometry: unknown }; Returns: number }
      st_coveredby:
        | { Args: { geog1: unknown; geog2: unknown }; Returns: boolean }
        | { Args: { geom1: unknown; geom2: unknown }; Returns: boolean }
      st_covers:
        | { Args: { geog1: unknown; geog2: unknown }; Returns: boolean }
        | { Args: { geom1: unknown; geom2: unknown }; Returns: boolean }
      st_crosses: { Args: { geom1: unknown; geom2: unknown }; Returns: boolean }
      st_curvetoline: {
        Args: { flags?: number; geom: unknown; tol?: number; toltype?: number }
        Returns: unknown
      }
      st_delaunaytriangles: {
        Args: { flags?: number; g1: unknown; tolerance?: number }
        Returns: unknown
      }
      st_difference: {
        Args: { geom1: unknown; geom2: unknown; gridsize?: number }
        Returns: unknown
      }
      st_disjoint: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      st_distance:
        | {
            Args: { geog1: unknown; geog2: unknown; use_spheroid?: boolean }
            Returns: number
          }
        | { Args: { geom1: unknown; geom2: unknown }; Returns: number }
      st_distancesphere:
        | { Args: { geom1: unknown; geom2: unknown }; Returns: number }
        | {
            Args: { geom1: unknown; geom2: unknown; radius: number }
            Returns: number
          }
      st_distancespheroid: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: number
      }
      st_dwithin: {
        Args: {
          geog1: unknown
          geog2: unknown
          tolerance: number
          use_spheroid?: boolean
        }
        Returns: boolean
      }
      st_equals: { Args: { geom1: unknown; geom2: unknown }; Returns: boolean }
      st_expand:
        | { Args: { box: unknown; dx: number; dy: number }; Returns: unknown }
        | {
            Args: { box: unknown; dx: number; dy: number; dz?: number }
            Returns: unknown
          }
        | {
            Args: {
              dm?: number
              dx: number
              dy: number
              dz?: number
              geom: unknown
            }
            Returns: unknown
          }
      st_force3d: { Args: { geom: unknown; zvalue?: number }; Returns: unknown }
      st_force3dm: {
        Args: { geom: unknown; mvalue?: number }
        Returns: unknown
      }
      st_force3dz: {
        Args: { geom: unknown; zvalue?: number }
        Returns: unknown
      }
      st_force4d: {
        Args: { geom: unknown; mvalue?: number; zvalue?: number }
        Returns: unknown
      }
      st_generatepoints:
        | { Args: { area: unknown; npoints: number }; Returns: unknown }
        | {
            Args: { area: unknown; npoints: number; seed: number }
            Returns: unknown
          }
      st_geogfromtext: { Args: { "": string }; Returns: unknown }
      st_geographyfromtext: { Args: { "": string }; Returns: unknown }
      st_geohash:
        | { Args: { geog: unknown; maxchars?: number }; Returns: string }
        | { Args: { geom: unknown; maxchars?: number }; Returns: string }
      st_geomcollfromtext: { Args: { "": string }; Returns: unknown }
      st_geometricmedian: {
        Args: {
          fail_if_not_converged?: boolean
          g: unknown
          max_iter?: number
          tolerance?: number
        }
        Returns: unknown
      }
      st_geometryfromtext: { Args: { "": string }; Returns: unknown }
      st_geomfromewkt: { Args: { "": string }; Returns: unknown }
      st_geomfromgeojson:
        | { Args: { "": Json }; Returns: unknown }
        | { Args: { "": Json }; Returns: unknown }
        | { Args: { "": string }; Returns: unknown }
      st_geomfromgml: { Args: { "": string }; Returns: unknown }
      st_geomfromkml: { Args: { "": string }; Returns: unknown }
      st_geomfrommarc21: { Args: { marc21xml: string }; Returns: unknown }
      st_geomfromtext: { Args: { "": string }; Returns: unknown }
      st_gmltosql: { Args: { "": string }; Returns: unknown }
      st_hasarc: { Args: { geometry: unknown }; Returns: boolean }
      st_hausdorffdistance: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: number
      }
      st_hexagon: {
        Args: { cell_i: number; cell_j: number; origin?: unknown; size: number }
        Returns: unknown
      }
      st_hexagongrid: {
        Args: { bounds: unknown; size: number }
        Returns: Record<string, unknown>[]
      }
      st_interpolatepoint: {
        Args: { line: unknown; point: unknown }
        Returns: number
      }
      st_intersection: {
        Args: { geom1: unknown; geom2: unknown; gridsize?: number }
        Returns: unknown
      }
      st_intersects:
        | { Args: { geog1: unknown; geog2: unknown }; Returns: boolean }
        | { Args: { geom1: unknown; geom2: unknown }; Returns: boolean }
      st_isvaliddetail: {
        Args: { flags?: number; geom: unknown }
        Returns: Database["public"]["CompositeTypes"]["valid_detail"]
        SetofOptions: {
          from: "*"
          to: "valid_detail"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      st_length:
        | { Args: { geog: unknown; use_spheroid?: boolean }; Returns: number }
        | { Args: { "": string }; Returns: number }
      st_letters: { Args: { font?: Json; letters: string }; Returns: unknown }
      st_linecrossingdirection: {
        Args: { line1: unknown; line2: unknown }
        Returns: number
      }
      st_linefromencodedpolyline: {
        Args: { nprecision?: number; txtin: string }
        Returns: unknown
      }
      st_linefromtext: { Args: { "": string }; Returns: unknown }
      st_linelocatepoint: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: number
      }
      st_linetocurve: { Args: { geometry: unknown }; Returns: unknown }
      st_locatealong: {
        Args: { geometry: unknown; leftrightoffset?: number; measure: number }
        Returns: unknown
      }
      st_locatebetween: {
        Args: {
          frommeasure: number
          geometry: unknown
          leftrightoffset?: number
          tomeasure: number
        }
        Returns: unknown
      }
      st_locatebetweenelevations: {
        Args: { fromelevation: number; geometry: unknown; toelevation: number }
        Returns: unknown
      }
      st_longestline: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: unknown
      }
      st_makebox2d: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: unknown
      }
      st_makeline: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: unknown
      }
      st_makevalid: {
        Args: { geom: unknown; params: string }
        Returns: unknown
      }
      st_maxdistance: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: number
      }
      st_minimumboundingcircle: {
        Args: { inputgeom: unknown; segs_per_quarter?: number }
        Returns: unknown
      }
      st_mlinefromtext: { Args: { "": string }; Returns: unknown }
      st_mpointfromtext: { Args: { "": string }; Returns: unknown }
      st_mpolyfromtext: { Args: { "": string }; Returns: unknown }
      st_multilinestringfromtext: { Args: { "": string }; Returns: unknown }
      st_multipointfromtext: { Args: { "": string }; Returns: unknown }
      st_multipolygonfromtext: { Args: { "": string }; Returns: unknown }
      st_node: { Args: { g: unknown }; Returns: unknown }
      st_normalize: { Args: { geom: unknown }; Returns: unknown }
      st_offsetcurve: {
        Args: { distance: number; line: unknown; params?: string }
        Returns: unknown
      }
      st_orderingequals: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      st_overlaps: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: boolean
      }
      st_perimeter: {
        Args: { geog: unknown; use_spheroid?: boolean }
        Returns: number
      }
      st_pointfromtext: { Args: { "": string }; Returns: unknown }
      st_pointm: {
        Args: {
          mcoordinate: number
          srid?: number
          xcoordinate: number
          ycoordinate: number
        }
        Returns: unknown
      }
      st_pointz: {
        Args: {
          srid?: number
          xcoordinate: number
          ycoordinate: number
          zcoordinate: number
        }
        Returns: unknown
      }
      st_pointzm: {
        Args: {
          mcoordinate: number
          srid?: number
          xcoordinate: number
          ycoordinate: number
          zcoordinate: number
        }
        Returns: unknown
      }
      st_polyfromtext: { Args: { "": string }; Returns: unknown }
      st_polygonfromtext: { Args: { "": string }; Returns: unknown }
      st_project: {
        Args: { azimuth: number; distance: number; geog: unknown }
        Returns: unknown
      }
      st_quantizecoordinates: {
        Args: {
          g: unknown
          prec_m?: number
          prec_x: number
          prec_y?: number
          prec_z?: number
        }
        Returns: unknown
      }
      st_reduceprecision: {
        Args: { geom: unknown; gridsize: number }
        Returns: unknown
      }
      st_relate: { Args: { geom1: unknown; geom2: unknown }; Returns: string }
      st_removerepeatedpoints: {
        Args: { geom: unknown; tolerance?: number }
        Returns: unknown
      }
      st_segmentize: {
        Args: { geog: unknown; max_segment_length: number }
        Returns: unknown
      }
      st_setsrid:
        | { Args: { geog: unknown; srid: number }; Returns: unknown }
        | { Args: { geom: unknown; srid: number }; Returns: unknown }
      st_sharedpaths: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: unknown
      }
      st_shortestline: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: unknown
      }
      st_simplifypolygonhull: {
        Args: { geom: unknown; is_outer?: boolean; vertex_fraction: number }
        Returns: unknown
      }
      st_split: { Args: { geom1: unknown; geom2: unknown }; Returns: unknown }
      st_square: {
        Args: { cell_i: number; cell_j: number; origin?: unknown; size: number }
        Returns: unknown
      }
      st_squaregrid: {
        Args: { bounds: unknown; size: number }
        Returns: Record<string, unknown>[]
      }
      st_srid:
        | { Args: { geog: unknown }; Returns: number }
        | { Args: { geom: unknown }; Returns: number }
      st_subdivide: {
        Args: { geom: unknown; gridsize?: number; maxvertices?: number }
        Returns: unknown[]
      }
      st_swapordinates: {
        Args: { geom: unknown; ords: unknown }
        Returns: unknown
      }
      st_symdifference: {
        Args: { geom1: unknown; geom2: unknown; gridsize?: number }
        Returns: unknown
      }
      st_symmetricdifference: {
        Args: { geom1: unknown; geom2: unknown }
        Returns: unknown
      }
      st_tileenvelope: {
        Args: {
          bounds?: unknown
          margin?: number
          x: number
          y: number
          zoom: number
        }
        Returns: unknown
      }
      st_touches: { Args: { geom1: unknown; geom2: unknown }; Returns: boolean }
      st_transform:
        | {
            Args: { from_proj: string; geom: unknown; to_proj: string }
            Returns: unknown
          }
        | {
            Args: { from_proj: string; geom: unknown; to_srid: number }
            Returns: unknown
          }
        | { Args: { geom: unknown; to_proj: string }; Returns: unknown }
      st_triangulatepolygon: { Args: { g1: unknown }; Returns: unknown }
      st_union:
        | { Args: { geom1: unknown; geom2: unknown }; Returns: unknown }
        | {
            Args: { geom1: unknown; geom2: unknown; gridsize: number }
            Returns: unknown
          }
      st_voronoilines: {
        Args: { extend_to?: unknown; g1: unknown; tolerance?: number }
        Returns: unknown
      }
      st_voronoipolygons: {
        Args: { extend_to?: unknown; g1: unknown; tolerance?: number }
        Returns: unknown
      }
      st_within: { Args: { geom1: unknown; geom2: unknown }; Returns: boolean }
      st_wkbtosql: { Args: { wkb: string }; Returns: unknown }
      st_wkttosql: { Args: { "": string }; Returns: unknown }
      st_wrapx: {
        Args: { geom: unknown; move: number; wrap: number }
        Returns: unknown
      }
      unlockrows: { Args: { "": string }; Returns: number }
      updategeometrysrid: {
        Args: {
          catalogn_name: string
          column_name: string
          new_srid_in: number
          schema_name: string
          table_name: string
        }
        Returns: string
      }
      visit_share_create: { Args: { p_visit: string }; Returns: string }
      webhook_create: {
        Args: { p_events: string[]; p_url: string }
        Returns: Json
      }
      webhook_mark: {
        Args: { p_body: string; p_code: number; p_id: number; p_ok: boolean }
        Returns: undefined
      }
      webhook_retry: { Args: { p_delivery: number }; Returns: undefined }
      webhook_take_due: { Args: { p_limit?: number }; Returns: Json }
    }
    Enums: {
      alarm_status: "attention" | "active" | "closed"
      device_kind: "app" | "hardware"
      task_status: "pending" | "assigned" | "in_progress" | "done" | "cancelled"
      user_role: "super_admin" | "admin" | "subadmin" | "operator" | "agent"
    }
    CompositeTypes: {
      geometry_dump: {
        path: number[] | null
        geom: unknown
      }
      valid_detail: {
        valid: boolean | null
        reason: string | null
        location: unknown
      }
    }
  }
}

type DatabaseWithoutInternals = Omit<Database, "__InternalSupabase">

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] &
        DefaultSchema["Views"])
    ? (DefaultSchema["Tables"] &
        DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
        Row: infer R
      }
      ? R
      : never
    : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Insert: infer I
      }
      ? I
      : never
    : never

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Update: infer U
      }
      ? U
      : never
    : never

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends (DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never) = never,
> = DefaultSchemaEnumNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
    ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
    : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends (PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never) = never,
> = PublicCompositeTypeNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
    ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
    : never

export const Constants = {
  public: {
    Enums: {
      alarm_status: ["attention", "active", "closed"],
      device_kind: ["app", "hardware"],
      task_status: ["pending", "assigned", "in_progress", "done", "cancelled"],
      user_role: ["super_admin", "admin", "subadmin", "operator", "agent"],
    },
  },
} as const

