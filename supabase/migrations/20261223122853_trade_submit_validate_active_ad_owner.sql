CREATE OR REPLACE FUNCTION public.trade_submit_enquiry(
  p_business_id uuid,
  p_advert_id uuid,
  p_category text,
  p_request jsonb,
  p_authorisation text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_client_id uuid := auth.uid();
  v_advert_business_id uuid;
  v_advert_status text;
  v_advert_expires_at timestamptz;
  v_enquiry_id uuid;
  v_sqlstate text;
  v_constraint text;
BEGIN
  IF v_client_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'AUTH_REQUIRED');
  END IF;

  IF p_advert_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ADVERT_REQUIRED');
  END IF;

  SELECT a.owner_id, a.status, a.expires_at
    INTO v_advert_business_id, v_advert_status, v_advert_expires_at
    FROM public.business_ads AS a
   WHERE a.id = p_advert_id
   FOR SHARE;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ADVERT_NOT_FOUND');
  END IF;

  IF v_advert_status IS DISTINCT FROM 'LIVE'
     OR v_advert_expires_at <= pg_catalog.now() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ADVERT_INACTIVE');
  END IF;

  IF p_business_id IS DISTINCT FROM v_advert_business_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'BUSINESS_MISMATCH');
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.business_profiles AS bp
     WHERE bp.owner_id = v_advert_business_id
  ) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'BUSINESS_PROFILE_NOT_FOUND');
  END IF;

  IF v_client_id = v_advert_business_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SELF_ENQUIRY');
  END IF;

  INSERT INTO public.trade_enquiries (
    business_id, advert_id, category, request, authorisation
  ) VALUES (
    v_advert_business_id, p_advert_id, p_category,
    coalesce(p_request, '{}'::jsonb), p_authorisation
  )
  RETURNING id INTO v_enquiry_id;

  RETURN jsonb_build_object('ok', true, 'id', v_enquiry_id);
EXCEPTION WHEN OTHERS THEN
  GET STACKED DIAGNOSTICS
    v_sqlstate = RETURNED_SQLSTATE,
    v_constraint = CONSTRAINT_NAME;
  RAISE LOG 'trade_submit_enquiry failed: SQLSTATE %, constraint %',
    coalesce(v_sqlstate, 'unknown'), coalesce(v_constraint, 'none');
  RETURN jsonb_build_object('ok', false, 'code', 'SUBMISSION_FAILED');
END;
$function$;

REVOKE ALL ON FUNCTION public.trade_submit_enquiry(uuid, uuid, text, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.trade_submit_enquiry(uuid, uuid, text, jsonb, text) TO authenticated;
