-- Turn the origin gate on (run once). To turn it off:
--   alter role authenticator reset pgrst.db_pre_request;  notify pgrst, 'reload config';
alter role authenticator set pgrst.db_pre_request = 'public.app_pre_request';
notify pgrst, 'reload config';
