"""Read provider capability names without displaying any connection secrets."""
import asyncio
from pathlib import Path
from dotenv import dotenv_values
from rocketride import RocketRideClient


async def main():
    env = dict(dotenv_values(Path(__file__).resolve().parents[1] / '.env'))
    client = RocketRideClient(uri=env.get('ROCKETRIDE_URI', ''),
                              auth=env.get('ROCKETRIDE_APIKEY', ''), env=env)
    try:
        await client.connect(timeout=12)
        print('RocketRide development connection: available')
        try:
            keys = await asyncio.wait_for(client.account.get_environment_keys(), 10)
            print('Configured provider environment key names:', keys)
        except Exception as error:
            print('Provider key discovery unavailable:', type(error).__name__)
    except Exception as error:
        print('RocketRide development connection unavailable:', type(error).__name__)
    finally:
        await client.disconnect()


if __name__ == '__main__':
    asyncio.run(main())
