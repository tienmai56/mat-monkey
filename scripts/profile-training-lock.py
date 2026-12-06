"""Measure the training command and its account lock separately on the disposable DB."""
import subprocess
from uuid import uuid4

PSQL = ["docker", "exec", "-i", "matmind-v2-postgres", "psql", "-X", "-qAt",
        "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-d", "matmind_test"]


def write_sample(owner):
    query = f"""
        begin;
        set local statement_timeout='10s';
        insert into auth.users(id) values ('{owner}');
        insert into public.profiles(id,name) values ('{owner}','Lock fixture');
        set local role authenticated;
        set local request.jwt.claim.sub='{owner}';
        do $sample$
        declare started timestamptz:=clock_timestamp(); acquired timestamptz;
        begin
          perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text,0));
          acquired:=clock_timestamp();
          perform public.training_write('create_past_session',jsonb_build_object(
             'title','Rounds','venue','Gym','timezone','UTC','starts_at',now()-interval '1 day','attendees','[]'::jsonb),gen_random_uuid());
          raise notice 'account lock wait %, training command %', acquired-started, clock_timestamp()-acquired;
        end $sample$;
        rollback;
    """
    subprocess.run(PSQL, input=query, text=True, check=True, timeout=15)


def main():
    owner = uuid4()
    print("Uncontended write", flush=True)
    write_sample(owner)
    print("Write while another transaction holds the same account lock for one second", flush=True)
    with subprocess.Popen(PSQL, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as holder:
        holder.stdin.write(f"begin; select pg_advisory_xact_lock(hashtextextended('{owner}',0));\n"
                           "\\echo locked\nselect pg_sleep(1); rollback;\n")
        holder.stdin.close()
        while (line := holder.stdout.readline()) and line.strip() != "locked":
            pass
        if not line:
            raise RuntimeError("Lock holder exited before acquiring the account lock")
        write_sample(owner)
        if holder.wait(timeout=5):
            raise RuntimeError("Lock holder failed")


if __name__ == "__main__":
    main()
