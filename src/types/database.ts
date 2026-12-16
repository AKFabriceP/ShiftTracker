│
▲  Ignoring supabase/config.toml because supabase/config.jsonc takes precedence. Delete the file you don't use.

export type Json = string | number | boolean | null | { [key: string]: Json | undefined } | Json[]

export type Database = {
  
  "graphql_public": {
          Tables: {
            [_ in never]: never
          }
          Views: {
            [_ in never]: never
          }
          Functions: {
            "graphql":
{ Args: { "extensions"?: Json,"operationName"?: string,"query"?: string,"variables"?: Json }; Returns: Json
                           }
          }
          Enums: {
            [_ in never]: never
          }
          CompositeTypes: {
            [_ in never]: never
          }
        },"public": {
          Tables: {
            "accepted_conflicts": {
                  Row: {
                    "created_at": string,"created_by": string,"note": string,"shift_a": number,"shift_b": number
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"created_by"?: string,"note": string,"shift_a": number,"shift_b": number
                  }
                  Update: {
                    "created_at"?: string,"created_by"?: string,"note"?: string,"shift_a"?: number,"shift_b"?: number
                  }
                  Relationships: [
                    {
      foreignKeyName: "accepted_conflicts_shift_a_fkey"
      columns: ["shift_a"]
isOneToOne: false
      referencedRelation: "shifts"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "accepted_conflicts_shift_a_fkey"
      columns: ["shift_a"]
isOneToOne: false
      referencedRelation: "v_shifts"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "accepted_conflicts_shift_b_fkey"
      columns: ["shift_b"]
isOneToOne: false
      referencedRelation: "shifts"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "accepted_conflicts_shift_b_fkey"
      columns: ["shift_b"]
isOneToOne: false
      referencedRelation: "v_shifts"
      referencedColumns: ["id"]
    }
                  ]
                },"assignments": {
                  Row: {
                    "employee_id": string,"id": number,"note": string | null,"planned_end": string,"planned_start": string,"position_id": number,"status": Database["public"]['Enums']["assignment_status"],"template_id": number | null,"work_date": string
                  }
                  ComputedFields: never
                  Insert: {
                    "employee_id": string,"id"?: never,"note"?: string | null,"planned_end": string,"planned_start": string,"position_id": number,"status"?: Database["public"]['Enums']["assignment_status"],"template_id"?: number | null,"work_date": string
                  }
                  Update: {
                    "employee_id"?: string,"id"?: never,"note"?: string | null,"planned_end"?: string,"planned_start"?: string,"position_id"?: number,"status"?: Database["public"]['Enums']["assignment_status"],"template_id"?: number | null,"work_date"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "assignments_employee_id_fkey"
      columns: ["employee_id"]
isOneToOne: false
      referencedRelation: "profiles"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "assignments_position_id_fkey"
      columns: ["position_id"]
isOneToOne: false
      referencedRelation: "positions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "assignments_template_id_fkey"
      columns: ["template_id"]
isOneToOne: false
      referencedRelation: "shift_templates"
      referencedColumns: ["id"]
    }
                  ]
                },"audit_log": {
                  Row: {
                    "action": string,"created_at": string,"created_by": string | null,"id": number,"new_data": Json | null,"old_data": Json | null,"row_id": string,"table_name": string
                  }
                  ComputedFields: never
                  Insert: {
                    "action": string,"created_at"?: string,"created_by"?: string | null,"id"?: never,"new_data"?: Json | null,"old_data"?: Json | null,"row_id": string,"table_name": string
                  }
                  Update: {
                    "action"?: string,"created_at"?: string,"created_by"?: string | null,"id"?: never,"new_data"?: Json | null,"old_data"?: Json | null,"row_id"?: string,"table_name"?: string
                  }
                  Relationships: [
                    
                  ]
                },"periods": {
                  Row: {
                    "end_date": string,"frozen_rounding": number | null,"id": number,"locked": boolean,"locked_at": string | null,"locked_by": string | null,"start_date": string
                  }
                  ComputedFields: never
                  Insert: {
                    "end_date": string,"frozen_rounding"?: number | null,"id"?: never,"locked"?: boolean,"locked_at"?: string | null,"locked_by"?: string | null,"start_date": string
                  }
                  Update: {
                    "end_date"?: string,"frozen_rounding"?: number | null,"id"?: never,"locked"?: boolean,"locked_at"?: string | null,"locked_by"?: string | null,"start_date"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "periods_locked_by_fkey"
      columns: ["locked_by"]
isOneToOne: false
      referencedRelation: "profiles"
      referencedColumns: ["id"]
    }
                  ]
                },"positions": {
                  Row: {
                    "active": boolean,"id": number,"name": string
                  }
                  ComputedFields: never
                  Insert: {
                    "active"?: boolean,"id"?: never,"name": string
                  }
                  Update: {
                    "active"?: boolean,"id"?: never,"name"?: string
                  }
                  Relationships: [
                    
                  ]
                },"profiles": {
                  Row: {
                    "active": boolean,"default_position_id": number | null,"email": string | null,"employee_number": string,"first_name": string,"id": string,"language": string,"last_name": string,"locked_until": string | null,"phone": string | null,"pin_failures": number,"role": Database["public"]['Enums']["user_role"]
                  }
                  ComputedFields: never
                  Insert: {
                    "active"?: boolean,"default_position_id"?: number | null,"email"?: string | null,"employee_number": string,"first_name": string,"id": string,"language"?: string,"last_name": string,"locked_until"?: string | null,"phone"?: string | null,"pin_failures"?: number,"role"?: Database["public"]['Enums']["user_role"]
                  }
                  Update: {
                    "active"?: boolean,"default_position_id"?: number | null,"email"?: string | null,"employee_number"?: string,"first_name"?: string,"id"?: string,"language"?: string,"last_name"?: string,"locked_until"?: string | null,"phone"?: string | null,"pin_failures"?: number,"role"?: Database["public"]['Enums']["user_role"]
                  }
                  Relationships: [
                    {
      foreignKeyName: "profiles_default_position_id_fkey"
      columns: ["default_position_id"]
isOneToOne: false
      referencedRelation: "positions"
      referencedColumns: ["id"]
    }
                  ]
                },"settings": {
                  Row: {
                    "default_language": string,"id": number,"last_close_date": string | null,"max_time": string,"min_time": string,"period_anchor_date": string | null,"period_length_days": number,"retention_days": number,"rounding_minutes": number,"timezone": string
                  }
                  ComputedFields: never
                  Insert: {
                    "default_language"?: string,"id"?: number,"last_close_date"?: string | null,"max_time"?: string,"min_time"?: string,"period_anchor_date"?: string | null,"period_length_days"?: number,"retention_days"?: number,"rounding_minutes"?: number,"timezone"?: string
                  }
                  Update: {
                    "default_language"?: string,"id"?: number,"last_close_date"?: string | null,"max_time"?: string,"min_time"?: string,"period_anchor_date"?: string | null,"period_length_days"?: number,"retention_days"?: number,"rounding_minutes"?: number,"timezone"?: string
                  }
                  Relationships: [
                    
                  ]
                },"shift_templates": {
                  Row: {
                    "active": boolean,"end_time": string,"id": number,"name": string,"position_id": number,"start_time": string
                  }
                  ComputedFields: never
                  Insert: {
                    "active"?: boolean,"end_time": string,"id"?: never,"name": string,"position_id": number,"start_time": string
                  }
                  Update: {
                    "active"?: boolean,"end_time"?: string,"id"?: never,"name"?: string,"position_id"?: number,"start_time"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "shift_templates_position_id_fkey"
      columns: ["position_id"]
isOneToOne: false
      referencedRelation: "positions"
      referencedColumns: ["id"]
    }
                  ]
                },"shifts": {
                  Row: {
                    "assignment_id": number | null,"auto_closed": boolean,"created_at": string,"created_by": string | null,"employee_id": string,"ends_at": string | null,"id": number,"note": string | null,"position_id": number,"source": Database["public"]['Enums']["shift_source"],"starts_at": string,"status": Database["public"]['Enums']["shift_status"],"time_range": unknown,"updated_at": string | null,"updated_by": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "assignment_id"?: number | null,"auto_closed"?: boolean,"created_at"?: string,"created_by"?: string | null,"employee_id": string,"ends_at"?: string | null,"id"?: never,"note"?: string | null,"position_id": number,"source": Database["public"]['Enums']["shift_source"],"starts_at": string,"status"?: Database["public"]['Enums']["shift_status"],"time_range"?: never,"updated_at"?: string | null,"updated_by"?: string | null
                  }
                  Update: {
                    "assignment_id"?: number | null,"auto_closed"?: boolean,"created_at"?: string,"created_by"?: string | null,"employee_id"?: string,"ends_at"?: string | null,"id"?: never,"note"?: string | null,"position_id"?: number,"source"?: Database["public"]['Enums']["shift_source"],"starts_at"?: string,"status"?: Database["public"]['Enums']["shift_status"],"time_range"?: never,"updated_at"?: string | null,"updated_by"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "shifts_assignment_id_fkey"
      columns: ["assignment_id"]
isOneToOne: false
      referencedRelation: "assignments"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "shifts_employee_id_fkey"
      columns: ["employee_id"]
isOneToOne: false
      referencedRelation: "profiles"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "shifts_position_id_fkey"
      columns: ["position_id"]
isOneToOne: false
      referencedRelation: "positions"
      referencedColumns: ["id"]
    }
                  ]
                }
          }
          Views: {
            "v_conflicts": {
                  Row: {
                    "overlap_start": string | null,"position_id": number | null,"shift_a": number | null,"shift_b": number | null,"type": string | null
                  }
                  ComputedFields: never
                  Relationships: [
                    
                  ]
                },"v_shifts": {
                  Row: {
                    "assignment_id": number | null,"auto_closed": boolean,"created_at": string,"created_by": string | null,"employee_id": string,"employee_number": string,"ends_at": string | null,"first_name": string,"id": number,"last_name": string,"local_date": string | null,"note": string | null,"out_of_range": boolean | null,"planned_end": string | null,"planned_start": string | null,"position_id": number,"position_name": string,"raw_hours": number | null,"source": Database["public"]['Enums']["shift_source"],"starts_at": string,"status": Database["public"]['Enums']["shift_status"],"time_range": unknown,"unscheduled": boolean | null,"updated_at": string | null,"updated_by": string | null
                  }
                  ComputedFields: never
                  Relationships: [
                    {
      foreignKeyName: "shifts_assignment_id_fkey"
      columns: ["assignment_id"]
isOneToOne: false
      referencedRelation: "assignments"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "shifts_employee_id_fkey"
      columns: ["employee_id"]
isOneToOne: false
      referencedRelation: "profiles"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "shifts_position_id_fkey"
      columns: ["position_id"]
isOneToOne: false
      referencedRelation: "positions"
      referencedColumns: ["id"]
    }
                  ]
                }
          }
          Functions: {
            "accept_conflict":
{ Args: { "p_a": number,"p_b": number,"p_note": string }; Returns: {
              "created_at": string,
"created_by": string,
"note": string,
"shift_a": number,
"shift_b": number
            }
                          SetofOptions: {
        from: "*"
        to: "accepted_conflicts"
        isOneToOne: true
        isSetofReturn: false
      } },
"admin_create_profile":
{ Args: { "p_fields": Json,"p_id": string }; Returns: {
              "active": boolean,
"default_position_id": number | null,
"email": string | null,
"employee_number": string,
"first_name": string,
"id": string,
"language": string,
"last_name": string,
"locked_until": string | null,
"phone": string | null,
"pin_failures": number,
"role": Database["public"]['Enums']["user_role"]
            }
                          SetofOptions: {
        from: "*"
        to: "profiles"
        isOneToOne: true
        isSetofReturn: false
      } },
"admin_update_profile":
{ Args: { "p_fields": Json,"p_id": string }; Returns: {
              "active": boolean,
"default_position_id": number | null,
"email": string | null,
"employee_number": string,
"first_name": string,
"id": string,
"language": string,
"last_name": string,
"locked_until": string | null,
"phone": string | null,
"pin_failures": number,
"role": Database["public"]['Enums']["user_role"]
            }
                          SetofOptions: {
        from: "*"
        to: "profiles"
        isOneToOne: true
        isSetofReturn: false
      } },
"approve_shifts":
{ Args: { "p_ids": (number)[] }; Returns: number
                           },
"check_last_admin":
{ Args: { "p_active": boolean,"p_id": string,"p_role": Database["public"]['Enums']["user_role"] }; Returns: undefined
                           },
"clock_in":
{ Args: { "p_position"?: number }; Returns: {
              "assignment_id": number | null,
"auto_closed": boolean,
"created_at": string,
"created_by": string | null,
"employee_id": string,
"ends_at": string | null,
"id": number,
"note": string | null,
"position_id": number,
"source": Database["public"]['Enums']["shift_source"],
"starts_at": string,
"status": Database["public"]['Enums']["shift_status"],
"time_range": unknown,
"updated_at": string | null,
"updated_by": string | null
            }
                          SetofOptions: {
        from: "*"
        to: "shifts"
        isOneToOne: true
        isSetofReturn: false
      } },
"clock_out":
{ Args: Record<PropertyKey, never>; Returns: {
              "assignment_id": number | null,
"auto_closed": boolean,
"created_at": string,
"created_by": string | null,
"employee_id": string,
"ends_at": string | null,
"id": number,
"note": string | null,
"position_id": number,
"source": Database["public"]['Enums']["shift_source"],
"starts_at": string,
"status": Database["public"]['Enums']["shift_status"],
"time_range": unknown,
"updated_at": string | null,
"updated_by": string | null
            }
                          SetofOptions: {
        from: "*"
        to: "shifts"
        isOneToOne: true
        isSetofReturn: false
      } },
"ensure_periods":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"fn_details":
{ Args: { "p_period": number }; Returns: {
              "auto_closed": boolean,"employee_number": string,"first_name": string,"last_name": string,"local_date": string,"local_end": string,"local_start": string,"note": string,"planned_end": string,"planned_start": string,"position_name": string,"raw_hours": number,"rounded_hours": number,"shift_id": number,"source": Database["public"]['Enums']["shift_source"],"status": Database["public"]['Enums']["shift_status"],"unscheduled": boolean
            }[]
                           },
"fn_totals":
{ Args: { "p_period": number }; Returns: {
              "employee_id": string,"employee_number": string,"first_name": string,"hours": number,"last_name": string,"open_count": number,"shift_count": number,"unapproved_count": number
            }[]
                           },
"is_admin":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"lock_period":
{ Args: { "p_approve_remaining"?: boolean,"p_id": number }; Returns: {
              "end_date": string,
"frozen_rounding": number | null,
"id": number,
"locked": boolean,
"locked_at": string | null,
"locked_by": string | null,
"start_date": string
            }
                          SetofOptions: {
        from: "*"
        to: "periods"
        isOneToOne: true
        isSetofReturn: false
      } },
"nightly_close":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"normalize_email":
{ Args: { "p": string }; Returns: string
                           },
"normalize_phone":
{ Args: { "p": string }; Returns: string
                           },
"ping":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"purge_retention":
{ Args: Record<PropertyKey, never>; Returns: undefined
                           },
"regularize_shifts":
{ Args: { "p_ids"?: (number)[],"p_period"?: number }; Returns: {
              "out_of_range_ids": (number)[],"updated_count": number
            }[]
                           },
"round_time":
{ Args: { "minutes": number,"ts": string }; Returns: string
                           },
"set_language":
{ Args: { "p_language": string }; Returns: undefined
                           },
"unlock_period":
{ Args: { "p_id": number }; Returns: {
              "end_date": string,
"frozen_rounding": number | null,
"id": number,
"locked": boolean,
"locked_at": string | null,
"locked_by": string | null,
"start_date": string
            }
                          SetofOptions: {
        from: "*"
        to: "periods"
        isOneToOne: true
        isSetofReturn: false
      } }
          }
          Enums: {
            "assignment_status": "scheduled"|"clocked"|"absent","shift_source": "clock"|"manual"|"admin","shift_status": "submitted"|"approved","user_role": "employee"|"admin"
          }
          CompositeTypes: {
            [_ in never]: never
          }
        }
}

type DatabaseWithoutInternals = Omit<Database, '__InternalSupabase'>

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
  ? (DefaultSchema["Tables"] & DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
      Row: infer R
    }
    ? R
    : never
  : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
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
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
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
  EnumName extends DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never = never
> = DefaultSchemaEnumNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
  ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
  : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never = never
> = PublicCompositeTypeNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
  ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
  : never

export const Constants = {
  "graphql_public": {
          Enums: {
            
          }
        },"public": {
          Enums: {
            "assignment_status": ["scheduled", "clocked", "absent"],"shift_source": ["clock", "manual", "admin"],"shift_status": ["submitted", "approved"],"user_role": ["employee", "admin"]
          }
        }
} as const
